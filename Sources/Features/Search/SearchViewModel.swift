import Foundation
import Observation

/// A row of the results, in the order shown (ADR 0072): films and series first, then every other kind found. Each row has
/// « Voir tout », a page of its own.
enum SearchSection: Hashable {
    case movies, series, spotlight, people, studios
}

/// « Voir tout » of a search's people.
struct PeopleSearchRoute: Hashable {
    let query: String
}

/// « Voir tout » of a search's studios: all those TMDB found.
struct StudiosSearchRoute: Hashable {
    let query: String
    let studios: [BrandHub]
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

    /// The rows to show, in order: films, series, the works of the person or studio the query names, people, studios.
    var sections: [SearchSection] {
        var sections: [SearchSection] = []
        if !movies.isEmpty { sections.append(.movies) }
        if !series.isEmpty { sections.append(.series) }
        if results.spotlight?.works.isEmpty == false { sections.append(.spotlight) }
        if !results.people.isEmpty { sections.append(.people) }
        // A studio the query names is already the spotlight's row.
        if !results.studios.isEmpty, results.spotlight?.studio == nil { sections.append(.studios) }
        return sections
    }

    /// The query the results answer: the correction when there is one, so « Voir tout » shows more of the same.
    var answeredQuery: String { results.correctedQuery ?? trimmedQuery }

    /// « Voir tout » of the films or the series.
    func seeAll(_ type: MediaType) -> BrandHub { .searchResults(query: answeredQuery, type: type) }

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
