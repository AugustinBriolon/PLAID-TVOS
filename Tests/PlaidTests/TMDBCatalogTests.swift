import Testing
@testable import Plaid

struct TMDBCatalogTests {
    /// Every genre used by a home row must map, or that row would fail to load.
    @Test(arguments: ["Action", "Adventure", "Animation", "Comedy", "Crime", "Documentary", "Drama", "Horror", "Sci-Fi", "Thriller"])
    func mapsEveryMovieHomeGenre(genre: String) {
        #expect(TMDBService.genreID(genre, type: .movie) != nil)
    }

    @Test(arguments: ["Action", "Animation", "Comedy", "Crime", "Documentary", "Drama", "Reality-TV", "Sci-Fi"])
    func mapsEverySeriesHomeGenre(genre: String) {
        #expect(TMDBService.genreID(genre, type: .series) != nil)
    }

    @Test func seriesUseTVGenreIDs() {
        #expect(TMDBService.genreID("Sci-Fi", type: .movie) == 878)
        #expect(TMDBService.genreID("Sci-Fi", type: .series) == 10765)
        #expect(TMDBService.genreID("Unknown", type: .movie) == nil)
    }

    /// Stream extensions expect IMDb episode ids; TMDB ids are only a fallback.
    @Test func episodeIDsUseIMDbWhenKnown() {
        #expect(TMDBService.episodeID(imdbID: "tt0903747", tmdbID: 1396, season: 2, episode: 5) == "tt0903747:2:5")
        #expect(TMDBService.episodeID(imdbID: nil, tmdbID: 1396, season: 0, episode: 1) == "tmdb:1396:0:1")
    }

    @Test func logoPrefersUILanguageThenEnglishThenTextless() {
        let logos: [(path: String, language: String?)] = [("/none.png", nil), ("/en.png", "en"), ("/fr.png", "fr")]
        #expect(TMDBService.pickLogo(logos, language: "fr") == "https://image.tmdb.org/t/p/w500/fr.png")
        #expect(TMDBService.pickLogo(logos, language: "de") == "https://image.tmdb.org/t/p/w500/en.png")
        #expect(TMDBService.pickLogo([("/none.png", nil)], language: "fr") == "https://image.tmdb.org/t/p/w500/none.png")
        #expect(TMDBService.pickLogo([], language: "fr") == nil)
    }
}
