import Testing
@testable import Plaid

struct SearchResultsTests {
    private func person(_ name: String, _ department: String = "Acting") -> SearchPerson {
        SearchPerson(member: CastMember(id: name, name: name), department: department)
    }

    @Test func aFullNameOrTheStartOfTheTopResultNamesAPerson() {
        let people = [person("Tom Hanks"), person("Tom Holland")]
        #expect(SearchResults.namedPerson("tom hanks", people: people, firstResultIsPerson: false)?.member.name == "Tom Hanks")
        #expect(SearchResults.namedPerson("bong joon-ho", people: [person("Bong Joon-ho", "Directing")], firstResultIsPerson: false) != nil)
        #expect(SearchResults.namedPerson("Tom Han", people: people, firstResultIsPerson: true)?.member.name == "Tom Hanks")
        // A title came first: « tom han » is not enough to put someone in front.
        #expect(SearchResults.namedPerson("tom han", people: people, firstResultIsPerson: false) == nil)
        #expect(SearchResults.namedPerson("to", people: people, firstResultIsPerson: true) == nil)
    }

    @Test func aStudioIsNamedByItsNameOrItsFirstWords() {
        let hub: (String) -> BrandHub = { name in
            BrandHub(id: name, name: name, subtitle: "Studio", category: .studio, querySource: .company(1), type: .movie,
                     accentColorHex: "#FFFFFF", systemSymbol: "building.2")
        }
        let studios = [hub("Pixar"), hub("Warner Bros. Pictures")]
        #expect(SearchResults.namedStudio("pixar", studios: studios, titles: [])?.name == "Pixar")
        #expect(SearchResults.namedStudio("Warner Bros.", studios: studios, titles: [])?.name == "Warner Bros. Pictures")
        #expect(SearchResults.namedStudio("pix", studios: studios, titles: []) == nil)
        // « Dune » is a film before it is a studio named « Dùne ».
        let dune = [MediaItem(id: "tmdb:438631", name: "Dune", type: .movie)]
        #expect(SearchResults.namedStudio("dune", studios: [hub("Dùne")], titles: dune) == nil)
    }

    @Test func guestAppearancesAreNotWork() {
        #expect(TMDBService.isSelfAppearance("Self"))
        #expect(TMDBService.isSelfAppearance("Self - Guest"))
        #expect(TMDBService.isSelfAppearance("Himself"))
        #expect(TMDBService.isSelfAppearance("Lui-même"))
        #expect(!TMDBService.isSelfAppearance("Forrest Gump"))
        #expect(!TMDBService.isSelfAppearance(nil))
    }

    @Test func roleNamesTheTrade() {
        #expect(person("A", "Directing").role == "Réalisation")
        #expect(person("A", "Acting").role == "Interprétation")
    }
}
