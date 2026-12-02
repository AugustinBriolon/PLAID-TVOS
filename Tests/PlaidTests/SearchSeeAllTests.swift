import Testing
@testable import Plaid

/// « Voir tout » of a search (ADR 0072): the films or series grid and the people page load page by page.
@MainActor
struct SearchSeeAllTests {
    private func movie(_ id: String) -> MediaItem { MediaItem(id: id, name: id, type: .movie) }

    @Test func theFilmsGridPagesThroughTheSearch() async {
        var service = StubService()
        service.searchPages = [1: [movie("a"), movie("b")], 2: [movie("b"), movie("c")]]
        let model = HubCatalogViewModel(hub: .searchResults(query: "dune", type: .movie), service: service)
        await model.loadInitial()
        #expect(model.items.map(\.id) == ["a", "b"])
        #expect(model.hasMore)
        await model.loadMore()
        // A title on two pages is shown once.
        #expect(model.items.map(\.id) == ["a", "b", "c"])
        #expect(!model.hasMore)
    }

    @Test func thePeoplePagePagesThroughTheSearch() async {
        var service = StubService()
        let person = { (id: String) in SearchPerson(member: CastMember(id: id, name: id), department: "Acting") }
        service.peoplePages = [1: [person("1"), person("2")], 2: [person("3")]]
        let model = PeopleSearchViewModel(query: "tom", service: service)
        await model.loadInitial()
        #expect(model.people.map(\.id) == ["1", "2"])
        await model.loadMore()
        #expect(model.people.map(\.id) == ["1", "2", "3"])
        #expect(!model.hasMore)
    }

    @Test func nobodyFoundIsSaidNotShownBlank() async {
        let model = PeopleSearchViewModel(query: "zorglub", service: StubService())
        await model.loadInitial()
        #expect(model.state.isFailure)
    }
}
