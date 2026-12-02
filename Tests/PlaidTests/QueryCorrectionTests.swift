import Testing
@testable import Plaid

struct QueryCorrectionTests {
    @Test func compactDropsPunctuationAccentsAndALeadingArticle() {
        #expect(QueryCorrection.compact("Spider-Man") == "spiderman")
        #expect(QueryCorrection.compact("L'Odyssée") == "odyssee")
        #expect(QueryCorrection.compact("Le Parrain") == "parrain")
        #expect(QueryCorrection.compact("The Batman") == "batman")
        // A lone article is the whole query, not an article.
        #expect(QueryCorrection.compact("Le") == "le")
    }

    @Test func similarityCountsASwapOnce() {
        #expect(QueryCorrection.similarity("spiederman", "Spider-Man") == 0.9)
        #expect(QueryCorrection.similarity("tiatnic", "Titanic") > 0.85)
        #expect(QueryCorrection.similarity("dune", "Dune") == 1)
        #expect(QueryCorrection.similarity("alien", "Barbie") < 0.5)
    }

    @Test func probesKeepTheStartOfOneWordAndEachWordOfSeveral() {
        #expect(QueryCorrection.probes(for: "spiederman") == ["spiederm", "spie", "spi"])
        #expect(QueryCorrection.probes(for: "christofer nolan") == ["christofer", "nolan"])
        #expect(QueryCorrection.probes(for: "harry poter") == ["harry", "poter"])
        // Too short to guess anything.
        #expect(QueryCorrection.probes(for: "up").isEmpty)
    }

    @Test func theClosestStartOfANameIsTheCorrection() {
        let names = ["Spider-Man : No Way Home", "Spider-Man", "Spirited Away", "Spencer"]
        #expect(QueryCorrection.best(for: "spiederman", among: names) == "Spider-Man")
        #expect(QueryCorrection.best(for: "christofer nolan", among: ["Christopher Nolan", "Christopher Lee"]) == "Christopher Nolan")
        // A film named after him comes first in TMDB's answer: the person's own name wins the tie.
        #expect(QueryCorrection.best(for: "christofer nolan",
                                     among: ["The Christopher Nolan Experience", "Christopher Nolan"]) == "Christopher Nolan")
        #expect(QueryCorrection.best(for: "harry poter", among: ["Harry Potter à l'école des sorciers"]) == "Harry Potter")
    }

    @Test func aRightOrUnrelatedQueryIsLeftAlone() {
        // Already right (punctuation aside): nothing to correct.
        #expect(QueryCorrection.best(for: "spiderman", among: ["Spider-Man"]) == nil)
        // Nothing close enough: the typed query stays.
        #expect(QueryCorrection.best(for: "zorglub", among: ["Spider-Man", "Zodiac"]) == nil)
        // Three letters are too few to guess from.
        #expect(QueryCorrection.best(for: "upp", among: ["Up"]) == nil)
    }
}
