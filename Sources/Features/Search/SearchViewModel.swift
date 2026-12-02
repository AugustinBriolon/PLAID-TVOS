import Foundation
import Observation

/// What the results show (ADR 0046).
enum SearchFilter: String, CaseIterable, Identifiable {
    case all = "Tout"
    case movies = "Films"
    case series = "Séries"
    case people = "Personnes"
    var id: Self { self }
}

/// Debounced live search over films, series, people and studios; a newer query always wins.
@MainActor
@Observable
final class SearchViewModel {
    var query = "" {
        didSet {
            guard query != oldValue else { return }
            searchesAsTyped = false
            scheduleSearch()
        }
    }
    /// The viewer asked for the text as typed, not the correction (« Rechercher « spiederman » »), until the query changes.
    private(set) var searchesAsTyped = false
    var filter: SearchFilter = .all
    private(set) var results = SearchResults()
    private(set) var suggestions: [MediaItem] = []
    private(set) var state: LoadState = .idle

    @ObservationIgnored private let service: MediaProviding
    @ObservationIgnored private let debounce: Duration
    @ObservationIgnored private var searchTask: Task<Void, Never>?

    init(service: MediaProviding = MediaService(), debounce: Duration = .milliseconds(400)) {
        self.service = service
        self.debounce = debounce
    }

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    var hasResults: Bool { !results.isEmpty }
    var movies: [MediaItem] { results.titles.filter { $0.type == .movie } }
    var series: [MediaItem] { results.titles.filter { $0.type == .series } }

    /// The titles the filter keeps, films and series mixed for « Tout ».
    var shownTitles: [MediaItem] {
        switch filter {
        case .all: results.titles
        case .movies: movies
        case .series: series
        case .people: []
        }
    }

    /// The spotlight's works the filter keeps; « Personnes » keeps none.
    var shownSpotlightWorks: [MediaItem] {
        guard let works = results.spotlight?.works else { return [] }
        switch filter {
        case .all: return works
        case .movies: return works.filter { $0.type == .movie }
        case .series: return works.filter { $0.type == .series }
        case .people: return []
        }
    }

    func loadSuggestions() async {
        guard suggestions.isEmpty else { return }
        suggestions = Array(((try? await service.fetchCatalog(type: .movie, genre: nil)) ?? []).prefix(30))
    }

    /// Exposed for tests; the UI goes through `query`.
    func waitForPendingSearch() async {
        await searchTask?.value
    }

    /// « Réessayer » after a failed search: the query has not changed, so `didSet` would not search again.
    func retry() { scheduleSearch() }

    /// « Rechercher « spiederman » » under a corrected search: the typed text, without correcting it.
    func searchAsTyped() {
        searchesAsTyped = true
        scheduleSearch()
    }

    private func scheduleSearch() {
        searchTask?.cancel()
        let term = trimmedQuery
        guard !term.isEmpty else {
            results = SearchResults()
            state = .idle
            return
        }
        searchTask = Task { [debounce] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            await search(term)
        }
    }

    private func search(_ term: String) async {
        state = .loading
        do {
            let found = try await service.searchAll(query: term, correcting: !searchesAsTyped)
            guard !Task.isCancelled, term == trimmedQuery else { return }
            results = found
            state = .loaded
        } catch {
            guard !Task.isCancelled, term == trimmedQuery else { return }
            state = .failure(error)
        }
    }
}
