import Testing
@testable import Plaid

struct SearchIndexTests {
    private let index = SearchIndex(names: [
        ("Hunger Games : L'Embrasement", 80), ("Hunger", 5), ("Spider-Man : No Way Home", 90), ("Game of Thrones", 95),
        ("Christopher Nolan", 40), ("Harry Potter à l'école des sorciers", 70), ("Le Parrain", 60),
    ])

    @Test func aMisspeltQueryBecomesTheKnownName() {
        #expect(index.correct("Hunnger Game") == "Hunger Games")
        #expect(index.correct("spiederman") == "Spider-Man")
        #expect(index.correct("harry poter") == "Harry Potter")
        #expect(index.correct("christofer nolan") == "Christopher Nolan")
    }

    @Test func onlyTheMisspeltWordChanges() {
        // No known name is close to the whole query: each word is corrected on its own.
        #expect(index.correct("hunnger thrones") == "Hunger thrones")
        // A leading article does not count, and the shortest way to write the name is given back.
        #expect(index.correct("the hunnger") == "Hunger")
        #expect(index.correct("parain") == "Parrain")
    }

    @Test func aKnownOrUnrelatedQueryIsLeftAlone() {
        #expect(index.correct("hunger games") == nil)
        #expect(index.correct("spiderman") == nil)
        #expect(index.correct("zorglub") == nil)
        // Too short to guess from.
        #expect(index.correct("gam") == nil)
    }

    @Test func theDistanceStopsAtItsLimit() {
        #expect(SearchIndex.distance(Array("hunnger".utf8), Array("hunger".utf8), atMost: 2) == 1)
        #expect(SearchIndex.distance(Array("tiatnic".utf8), Array("titanic".utf8), atMost: 2) == 1)
        #expect(SearchIndex.distance(Array("alien".utf8), Array("barbie".utf8), atMost: 2) == nil)
    }

    /// The index shipped with the app: big enough, and it knows the owner's example.
    @Test func theBundledIndexCorrectsTheOwnersExample() throws {
        let bundled = try #require(SearchIndex.bundled)
        #expect(bundled.correct("Hunnger Game") == "Hunger Games")
        #expect(bundled.correct("spiederman") == "Spider-Man")
    }
}
