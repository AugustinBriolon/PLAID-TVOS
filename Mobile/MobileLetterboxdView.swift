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
    /// Watchlist films found in the export, offered for My List: never added without the viewer's choice.
    @State private var watchlistOffer: [MediaItem]?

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
                Text("Sur letterboxd.com : Réglages › Import & Export › Export Your Data. Décompressez le fichier reçu dans Fichiers, puis choisissez « watched.csv », « ratings.csv » et « watchlist.csv ». Les films de la watchlist vous sont proposés pour Ma liste, rien n’y est ajouté sans votre choix.")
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
        .sheet(isPresented: Binding(get: { watchlistOffer != nil }, set: { if !$0 { watchlistOffer = nil } })) {
            if let items = watchlistOffer {
                LetterboxdWatchlistOffer(items: items) { chosen in
                    let added = LetterboxdImport.addToMyList(chosen, library: library)
                    if added > 0, let previous = result {
                        result = .init(message: previous.message + " · \(added) ajouté\(added > 1 ? "s" : "") à Ma liste", succeeded: true)
                    }
                    watchlistOffer = nil
                }
            }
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
        var seen: [LetterboxdImport.Film] = []
        var watchlist: [LetterboxdImport.Film] = []
        for url in urls {
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            // watchlist.csv has the same columns as watched.csv: only its name says these films are not seen.
            if url.lastPathComponent.lowercased().contains("watchlist") {
                watchlist += LetterboxdImport.parseCSV(text)
            } else {
                seen += LetterboxdImport.parseCSV(text)
            }
        }
        guard !seen.isEmpty || !watchlist.isEmpty else {
            result = .init(message: "Aucun film trouvé : choisissez « watched.csv », « ratings.csv » ou « watchlist.csv ».", succeeded: false)
            return
        }
        let service = MediaService()
        let total = seen.count + watchlist.count
        lookedUp = (0, total)
        var message: String?
        if !seen.isEmpty {
            message = await LetterboxdImport.apply(seen, to: library, service: service) { lookedUp = ($0, total) }.message
        }
        if !watchlist.isEmpty {
            let offset = seen.count
            let matches = await LetterboxdImport.match(watchlist, service: service, language: AppPreferences.shared.metadataLanguage) {
                lookedUp = (offset + $0, total)
            }
            let offered = matches.items.map(\.item).filter { !library.isInMyList($0.id) && !library.isSeen(anyOf: [$0.id]) }
            let watchlistNote = offered.isEmpty
                ? "Watchlist : rien de nouveau pour Ma liste"
                : "Watchlist : \(offered.count) film\(offered.count > 1 ? "s" : "") à ajouter"
            message = [message, watchlistNote].compactMap { $0 }.joined(separator: " · ")
            if !offered.isEmpty { watchlistOffer = offered }
        }
        result = .init(message: message ?? "", succeeded: true)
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

/// The Letterboxd watchlist, offered for My List: every film is ticked, the viewer unticks or adds them all.
private struct LetterboxdWatchlistOffer: View {
    let items: [MediaItem]
    let onAdd: ([MediaItem]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var unticked: Set<String> = []

    private var chosen: [MediaItem] { items.filter { !unticked.contains($0.id) } }

    var body: some View {
        NavigationStack {
            List(items) { item in
                Button {
                    if unticked.contains(item.id) { unticked.remove(item.id) } else { unticked.insert(item.id) }
                } label: {
                    HStack(spacing: Theme.Spacing.s) {
                        RemoteImage(url: item.posterURL, maxPixel: 200)
                            .frame(width: 44, height: 66)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.body.weight(.semibold))
                            if let year = item.releaseInfo { Text(year).font(.footnote).foregroundStyle(Theme.Palette.textSecondary) }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: unticked.contains(item.id) ? "circle" : "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(unticked.contains(item.id) ? Theme.Palette.textTertiary : Theme.Palette.accent)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(unticked.contains(item.id) ? [] : .isSelected)
            }
            .navigationTitle("Votre watchlist")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                Button {
                    onAdd(chosen)
                } label: {
                    Text(chosen.isEmpty ? "Aucun film choisi" : "Ajouter \(chosen.count) film\(chosen.count > 1 ? "s" : "") à Ma liste")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.Palette.accent)
                .controlSize(.large)
                .disabled(chosen.isEmpty)
                .padding()
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Plus tard") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button(unticked.isEmpty ? "Tout décocher" : "Tout cocher") {
                        unticked = unticked.isEmpty ? Set(items.map(\.id)) : []
                    }
                }
            }
        }
    }
}
