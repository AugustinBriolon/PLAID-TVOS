import Testing
@testable import Plaid

struct LibraryFilterTests {
    private let list = [
        MediaItem(id: "1", name: "Spider-Man : No Way Home", type: .movie),
        MediaItem(id: "2", name: "Le Parrain", type: .movie),
        MediaItem(id: "3", name: "Les Simpson", type: .series),
    ]

    @Test func keepsTitlesHoldingTheQuery() {
        #expect(LibraryFilter.matching(list, query: "spiderman").map(\.id) == ["1"])
        #expect(LibraryFilter.matching(list, query: "PARRAIN").map(\.id) == ["2"])
        #expect(LibraryFilter.matching(list, query: "simp").map(\.id) == ["3"])
        #expect(LibraryFilter.matching(list, query: "  ").map(\.id) == ["1", "2", "3"])
    }

    @Test func aTypoStillFindsTheTitle() {
        #expect(LibraryFilter.matching(list, query: "spiederman").map(\.id) == ["1"])
        #expect(LibraryFilter.matching(list, query: "simpsno").map(\.id) == ["3"])
        #expect(LibraryFilter.matching(list, query: "zorglub").isEmpty)
    }
}
