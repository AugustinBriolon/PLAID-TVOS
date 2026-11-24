import SwiftUI
import UniformTypeIdentifiers

/// Letterboxd for the active profile (ADR 0047): a username whose public diary is read again at each launch, and a
/// one-off import of the account's CSV export for the whole history.
struct MobileLetterboxdView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(ProfileStore.self) private var profiles
    @State private var username = ""
    @State private var isWorking = false
    @State private var result: LetterboxdSync.Outcome?
    @State private var importsCSV = false

    var body: some View {
        List {
            Section {
                TextField("Nom d’utilisateur", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    .submitLabel(.done)
                    .onSubmit { Task { await syncFeed() } }
                Button {
                    Task { await syncFeed() }
                } label: {
                    // The spinner takes the icon's place: a separate section pushed the page around.
                    if isWorking {
                        Label { Text("Import en cours…") } icon: { ProgressView() }
                    } else {
                        Label("Importer mon journal", systemImage: "arrow.down.circle")
                    }
                }
                .disabled(LetterboxdImport.feedURL(username: username) == nil || isWorking)
            } header: {
                Text("Profil Letterboxd")
            } footer: {
                Text("Votre profil doit être public. Plaid lit les cinquante derniers films de votre journal, puis le relit à chaque ouverture de l’app. Aucun mot de passe n’est demandé.")
            }
            Section {
                Button {
                    importsCSV = true
                } label: {
                    Label("Importer un export complet", systemImage: "doc.text")
                }
                .disabled(isWorking)
            } footer: {
                Text("Sur letterboxd.com : Réglages › Import & Export › Export Your Data. Décompressez le fichier reçu dans Fichiers, puis choisissez « watched.csv » et « ratings.csv ».")
            }
            if let result {
                Section("Dernier import") {
                    Label {
                        Text(result.message)
                    } icon: {
                        Image(systemName: result.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(result.succeeded ? Theme.Palette.match : Theme.Palette.danger)
                    }
                    .opacity(isWorking ? 0.4 : 1)
                }
            }
            Section {
                Text("Les films vus sont marqués « Déjà vu ». Un cœur ou une note de 4 étoiles et plus donne « J’aime », 2 étoiles ou moins « Je n’aime pas ». Vos avis déjà donnés dans Plaid sont gardés. Tout cela affine « Pourrait vous plaire ».")
                    .font(.footnote)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
        .navigationTitle("Letterboxd")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { username = LetterboxdSync.username(for: profiles.activeID) ?? "" }
        .fileImporter(isPresented: $importsCSV, allowedContentTypes: [.commaSeparatedText, .plainText], allowsMultipleSelection: true) { picked in
            guard case .success(let urls) = picked else { return }
            Task { await importCSV(urls) }
        }
    }

    private func syncFeed() async {
        LetterboxdSync.setUsername(username, for: profiles.activeID)
        isWorking = true
        defer { isWorking = false }
        result = await LetterboxdSync.importFeed(profileID: profiles.activeID, library: library)
    }

    private func importCSV(_ urls: [URL]) async {
        isWorking = true
        defer { isWorking = false }
        var films: [LetterboxdImport.Film] = []
        for url in urls {
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            if let text = try? String(contentsOf: url, encoding: .utf8) { films += LetterboxdImport.parseCSV(text) }
        }
        guard !films.isEmpty else {
            result = .init(message: "Aucun film trouvé dans ce fichier : choisissez « watched.csv » ou « ratings.csv ».", succeeded: false)
            return
        }
        result = .init(message: await LetterboxdImport.apply(films, to: library, service: MediaService()).message, succeeded: true)
    }
}

/// The profile's Letterboxd username and the feed refresh, kept on this device.
enum LetterboxdSync {
    /// The feed only changes when the member logs a film: reading it more often than this is wasted.
    static let refreshInterval: TimeInterval = 6 * 3600

    static func username(for profileID: UUID) -> String? {
        UserDefaults.standard.string(forKey: "letterboxd.\(profileID.uuidString).username")
    }

    static func setUsername(_ name: String, for profileID: UUID) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(trimmed.isEmpty ? nil : trimmed, forKey: "letterboxd.\(profileID.uuidString).username")
    }

    struct Outcome: Equatable {
        var message: String
        var succeeded: Bool
    }

    /// Reads the diary feed and applies it; the message to show, or why it failed.
    @MainActor
    static func importFeed(profileID: UUID, library: LibraryStore) async -> Outcome {
        guard let name = username(for: profileID), let url = LetterboxdImport.feedURL(username: name) else {
            return Outcome(message: "Nom d’utilisateur invalide.", succeeded: false)
        }
        guard let (data, response) = try? await URLSession.shared.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else {
            return Outcome(message: "Profil introuvable ou privé sur Letterboxd.", succeeded: false)
        }
        UserDefaults.standard.set(Date(), forKey: "letterboxd.\(profileID.uuidString).lastSync")
        let films = LetterboxdImport.parseFeed(data)
        guard !films.isEmpty else { return Outcome(message: "Aucun film dans le journal de ce profil.", succeeded: false) }
        return Outcome(message: await LetterboxdImport.apply(films, to: library, service: MediaService()).message, succeeded: true)
    }

    /// At launch: the feed again when a username is set and the last read is older than `refreshInterval`.
    @MainActor
    static func refreshIfDue(profileID: UUID, library: LibraryStore) async {
        guard username(for: profileID) != nil else { return }
        let last = UserDefaults.standard.object(forKey: "letterboxd.\(profileID.uuidString).lastSync") as? Date
        guard last.map({ Date().timeIntervalSince($0) > refreshInterval }) ?? true else { return }
        _ = await importFeed(profileID: profileID, library: library)
    }
}
