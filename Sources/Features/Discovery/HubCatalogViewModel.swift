import Foundation
import Observation

/// Pages of titles for a studio, a network or a streaming platform; shared by the Apple TV and iPhone pages.
@MainActor
@Observable
final class HubCatalogViewModel {
    let hub: BrandHub
    private(set) var items: [MediaItem] = []
    private(set) var state: LoadState = .idle
    private(set) var isLoadingMore = false
    @ObservationIgnored private var page = 0
    @ObservationIgnored private var totalPages = 1
    @ObservationIgnored private let service: MediaProviding

    init(hub: BrandHub, service: MediaProviding = MediaService()) {
        self.hub = hub
        self.service = service
    }

    var hasMore: Bool { page < totalPages }

    func loadInitial() async {
        guard state == .idle || state.isFailure else { return }
        state = .loading
        page = 0
        totalPages = 1
        items = []
        await appendPage(1)
        // The fetchers never throw: a first page with nothing is a failed request far more often than an empty
        // hub, and « Aucun contenu » gave no way to try again.
        state = items.isEmpty ? .failed("Aucun contenu pour le moment. Vérifiez votre connexion, puis réessayez.") : .loaded
    }

    func loadMore() async {
        guard state == .loaded, hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        await appendPage(page + 1)
        isLoadingMore = false
    }

    private func appendPage(_ next: Int) async {
        let lang = AppPreferences.shared.metadataLanguage
        let result: DiscoverPage
        switch hub.querySource {
        case .company(let companyID):
            result = await service.fetchByCompany(companyID: companyID, language: lang, page: next)
        case .network(let networkID):
            result = await service.fetchByNetwork(networkID: networkID, language: lang, page: next)
        case .watchProvider(let providerID, let region):
            result = await service.fetchByWatchProvider(type: hub.type, providerID: providerID, language: lang, region: region, page: next)
        case .search(let query):
            result = await service.searchPage(type: hub.type, query: query, page: next)
        }
        page = result.page
        totalPages = result.totalPages
        var seen = Set(items.map(\.id))
        for item in result.items where seen.insert(item.id).inserted {
            items.append(item)
        }
    }
}
