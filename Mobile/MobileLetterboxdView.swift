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
    /// Films looked up so far during a long import, out of the total.
    @State private var lookedUp: (done: Int, total: Int)?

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
                    if let lookedUp {
                        Label { Text("Recherche des films… \(lookedUp.done) / \(lookedUp.total)") } icon: { ProgressView() }
                    } else {
                        Label("Importer un export complet", systemImage: "doc.text")
                    }
                }
                .disabled(isWorking)
                if let lookedUp {
                    ProgressView(value: Double(lookedUp.done), total: Double(max(lookedUp.total, 1)))
                        .tint(Theme.Palette.accent)
                }
            } footer: {
                Text("Sur letterboxd.com : Réglages › Import & Export › Export Your Data, puis choisissez ici le fichier .zip reçu. Plaid reprend tous vos films vus, vos notes, vos coups de cœur et votre watchlist, ajoutée à Ma liste. Rien n’est retiré de Ma liste.")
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
        .fileImporter(isPresented: $importsCSV, allowedContentTypes: [.zip, .commaSeparatedText, .plainText], allowsMultipleSelection: true) { picked in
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
        defer { isWorking = false; lookedUp = nil }
        let export = LetterboxdImport.parseExport(Self.exportFiles(urls))
        guard !export.isEmpty else {
            result = .init(message: "Aucun film trouvé : choisissez le fichier .zip de l’export Letterboxd.", succeeded: false)
            return
        }
        let service = MediaService()
        let total = export.seen.count + export.watchlist.count
        lookedUp = (0, total)
        var parts: [String] = []
        if !export.seen.isEmpty {
            parts.append(await LetterboxdImport.apply(export.seen, to: library, service: service) { lookedUp = ($0, total) }.message)
        }
        if !export.watchlist.isEmpty {
            let offset = export.seen.count
            let matches = await LetterboxdImport.match(export.watchlist, service: service, language: AppPreferences.shared.metadataLanguage) {
                lookedUp = (offset + $0, total)
            }
            let added = LetterboxdImport.addWatchlist(matches, to: library)
            parts.append(added == 0 ? "Watchlist : Ma liste déjà à jour" : "\(added) film\(added > 1 ? "s" : "") de la watchlist ajouté\(added > 1 ? "s" : "") à Ma liste")
        }
        result = .init(message: parts.joined(separator: " · "), succeeded: true)
    }

    /// The CSV files picked, or those inside a picked zip, by their path in the export.
    private static func exportFiles(_ urls: [URL]) -> [String: String] {
        var files: [String: String] = [:]
        for url in urls {
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            if let zipped = ZipArchive.files(in: data) {
                for (path, file) in zipped { files[path] = String(data: file, encoding: .utf8) }
            } else {
                files[url.lastPathComponent] = String(data: data, encoding: .utf8)
            }
        }
        return files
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
