import Foundation
import Observation

/// « Voir tout » of a search's people: every person TMDB finds for the query, page by page (ADR 0072). Shared by the
/// Apple TV and iPhone pages.
@MainActor
@Observable
final class PeopleSearchViewModel {
    let query: String
    private(set) var people: [SearchPerson] = []
    private(set) var state: LoadState = .idle
    private(set) var isLoadingMore = false
    @ObservationIgnored private var page = 0
    @ObservationIgnored private var totalPages = 1
    @ObservationIgnored private let service: MediaProviding

    init(query: String, service: MediaProviding = MediaService()) {
        self.query = query
        self.service = service
    }

    var hasMore: Bool { page < totalPages }

    func loadInitial() async {
        guard state == .idle || state.isFailure else { return }
        state = .loading
        page = 0
        totalPages = 1
        people = []
        await appendPage(1)
        state = people.isEmpty ? .failed("Aucune personne pour « \(query) ». Vérifiez votre connexion, puis réessayez.") : .loaded
    }

    func loadMore() async {
        guard state == .loaded, hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        await appendPage(page + 1)
        isLoadingMore = false
    }

    private func appendPage(_ next: Int) async {
        let found = await service.searchPeople(query: query, page: next)
        page = next
        totalPages = found.totalPages
        var seen = Set(people.map(\.id))
        people += found.people.filter { seen.insert($0.id).inserted }
    }
}
