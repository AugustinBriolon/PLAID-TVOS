import Foundation
import Testing
@testable import Plaid

struct LetterboxdImportTests {
    private let feed = """
    <?xml version='1.0' encoding='utf-8'?>
    <rss version="2.0" xmlns:letterboxd="https://letterboxd.com" xmlns:tmdb="https://themoviedb.org"><channel>
    <item><title>Black Bag, 2025 - ★★★★</title><letterboxd:filmTitle>Black Bag</letterboxd:filmTitle>
    <letterboxd:filmYear>2025</letterboxd:filmYear><letterboxd:memberRating>4.0</letterboxd:memberRating>
    <letterboxd:memberLike>No</letterboxd:memberLike><tmdb:movieId>1233575</tmdb:movieId><description><![CDATA[<p>x</p>]]></description></item>
    <item><title>A list</title><description>no film</description></item>
    <item><letterboxd:filmTitle>Cats</letterboxd:filmTitle><letterboxd:filmYear>2019</letterboxd:filmYear>
    <letterboxd:memberRating>1.5</letterboxd:memberRating><tmdb:movieId>536869</tmdb:movieId></item>
    <item><letterboxd:filmTitle>Paddington 2</letterboxd:filmTitle><letterboxd:memberLike>Yes</letterboxd:memberLike><tmdb:movieId>346648</tmdb:movieId></item>
    </channel></rss>
    """

    @Test func readsTheDiaryFeedAndSkipsLists() {
        let films = LetterboxdImport.parseFeed(Data(feed.utf8))
        #expect(films.map(\.tmdbID) == [1233575, 536869, 346648])
        #expect(films.map(\.feedback) == [.liked, .disliked, .liked])
        #expect(films[0].year == "2025")
    }

    @Test func readsTheCSVExportWithQuotedNames() {
        let csv = "Date,Name,Year,Letterboxd URI,Rating\r\n2024-01-02,\"Crouching Tiger, Hidden Dragon\",2000,https://boxd.it/x,4.5\r\n2024-01-03,Cats,2019,https://boxd.it/y,1\r\n2024-01-04,\"The \"\"Real\"\" One\",2010,https://boxd.it/z,3\r\n"
        let films = LetterboxdImport.parseCSV(csv)
        #expect(films.map(\.name) == ["Crouching Tiger, Hidden Dragon", "Cats", "The \"Real\" One"])
        #expect(films.map(\.feedback) == [.liked, .disliked, nil])
        #expect(LetterboxdImport.parseCSV("Date,Name,Year\n2024-01-02,Alien,1979\n").first?.rating == nil)
    }

    @Test func onlyPlainUsernamesMakeAFeedURL() {
        #expect(LetterboxdImport.feedURL(username: " @dave ")?.absoluteString == "https://letterboxd.com/dave/rss/")
        #expect(LetterboxdImport.feedURL(username: "a/b?c") == nil)
        #expect(LetterboxdImport.feedURL(username: "") == nil)
    }

    @MainActor
    @Test func marksSeenAndKeepsOpinionsAlreadyGiven() async {
        var service = StubService()
        service.searchResults = [.movie: [MediaItem(id: "tmdb:348", name: "Alien", type: .movie, releaseInfo: "1979")]]
        service.curated = [MediaItem(id: "tmdb:348", name: "Alien", type: .movie), MediaItem(id: "tmdb:536869", name: "Cats", type: .movie)]
        let library = LibraryStore(defaults: UserDefaults(suiteName: "letterboxd-\(UUID())")!)
        library.setFeedback(.liked, for: MediaItem(id: "tmdb:536869", name: "Cats", type: .movie))
        let films = [LetterboxdImport.Film(name: "Alien", year: "1979", rating: 5),
                     LetterboxdImport.Film(tmdbID: 536869, name: "Cats", rating: 1),
                     LetterboxdImport.Film(name: "Nowhere", year: "2001")]
        let summary = await LetterboxdImport.apply(films, to: library, service: service, language: "fr-FR")
        #expect(summary.seen == 2)
        #expect(summary.liked == 1)    // Alien
        #expect(summary.disliked == 0) // Cats was already liked in Plaid: kept
        #expect(summary.notFound == 1)
        #expect(library.isSeen(anyOf: ["tmdb:348"]))
        #expect(library.feedbackEntries.first { $0.id == "tmdb:536869" }?.value == .liked)
        #expect(summary.message == "2 films marqués vus · 1 J’aime · 1 introuvable sur TMDB")

        // The same diary again: nothing new, said as such rather than « 0 film marqué vu ».
        let again = await LetterboxdImport.apply(films, to: library, service: service, language: "fr-FR")
        #expect(again.seen == 0)
        #expect(again.alreadySeen == 2)
        #expect(again.message == "Déjà à jour : 2 films de votre journal sont déjà marqués vus. 1 introuvable sur TMDB.")
    }

    @Test func matchesMoreFilmsThanSearchesRunAtOnceAndReportsProgress() async {
        var service = StubService()
        let names = (1...20).map { "Film \($0)" }
        service.searchResults = [.movie: names.enumerated().map { MediaItem(id: "tmdb:\($0.offset + 1)", name: $0.element, type: .movie, releaseInfo: "2001") }]
        service.curated = names.indices.map { MediaItem(id: "tmdb:\($0 + 1)", name: names[$0], type: .movie) }
        let films = names.map { LetterboxdImport.Film(name: $0, year: "2001") } + [LetterboxdImport.Film(name: "Absent", year: "1999")]
        var reported: [Int] = []
        let matches = await LetterboxdImport.match(films, service: service, language: "fr-FR") { reported.append($0) }
        // « Film 1 » also matches « Film 10 »…« Film 19 » by name: the year and the first result settle it.
        #expect(matches.items.count + matches.notFound == films.count)
        #expect(matches.notFound >= 1)
        #expect(reported.last == films.count)
    }

    @MainActor
    @Test func watchlistFilmsAreAddedToMyListOnlyWhenChosenAndOnce() {
        let library = LibraryStore(defaults: UserDefaults(suiteName: "letterboxd-watchlist-\(UUID())")!)
        let alien = MediaItem(id: "tmdb:348", name: "Alien", type: .movie)
        let heat = MediaItem(id: "tmdb:949", name: "Heat", type: .movie)
        library.toggleMyList(alien)
        #expect(LetterboxdImport.addToMyList([alien, heat], library: library) == 1)
        #expect(library.isInMyList("tmdb:348"), "already there: not toggled off")
        #expect(library.isInMyList("tmdb:949"))
    }
}
