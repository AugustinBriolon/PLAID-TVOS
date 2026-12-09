import AppIntents
import Observation

/// A search asked through Siri (« Rechercher Iron Man dans Plaid »): the Siri button belongs to the system on Apple TV,
/// so this is how a voice search reaches Plaid from anywhere. RootView opens the Search tab, SearchView takes the term.
@MainActor @Observable
final class VoiceSearch {
    static let shared = VoiceSearch()
    var term: String?
}

struct SearchInPlaidIntent: ShowInAppSearchResultsIntent {
    static let title: LocalizedStringResource = "Rechercher dans Plaid"
    static let searchScopes: [StringSearchScope] = [.general]

    @Parameter(title: "Recherche", requestValueDialog: "Que voulez-vous regarder ?")
    var criteria: StringSearchCriteria

    @MainActor
    func perform() async throws -> some IntentResult {
        VoiceSearch.shared.term = criteria.term
        return .result()
    }
}

struct PlaidShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SearchInPlaidIntent(),
            phrases: ["Rechercher dans \(.applicationName)", "Chercher dans \(.applicationName)"],
            shortTitle: "Rechercher",
            systemImageName: "magnifyingglass"
        )
    }
}
