import Testing
import Foundation
@testable import Plaid

@MainActor
struct HomeViewModelTests {
    @Test func buildsTop10TrendingAndGenreRows() async {
        var service = StubService()
        service.catalogs["movie/top"] = (0..<14).map { movie("m\($0)", background: $0 == 0 ? nil : "https://bg") }
        service.catalogs["movie/Action"] = [movie("a1")]
        let model = HomeViewModel(scope: .movie, service: service)
        await model.loadIfNeeded()
        #expect(model.state == .loaded)
        #expect(model.top10.count == 10)
        #expect(model.billboard?.id == "m1")
        #expect(model.shelves.map(\.title) == ["Films populaires", "Action"])
    }

    @Test func failsOnlyWhenEverythingFails() async {
        var service = StubService()
        service.failingCatalogs = ["*"]
        let model = HomeViewModel(scope: .series, service: service, retryDelays: [.zero])
        await model.load()
        guard case .failed = model.state else {
            Issue.record("expected failure, got \(model.state)")
            return
        }
    }

    @Test func aNetworkBlipAtLaunchStillLoadsTheHome() async {
        var service = StubService()
        service.catalogs["movie/top"] = [movie("m1"), movie("m2")]
        service.outage = CatalogOutage(failures: 2)
        let model = HomeViewModel(scope: .movie, service: service, retryDelays: [.zero, .zero])
        await model.loadIfNeeded()
        #expect(model.state == .loaded)
        #expect(model.billboard != nil)
    }

    @Test func retryAfterAFailureLoadsAgain() async {
        var service = StubService()
        service.catalogs["movie/top"] = [movie("m1")]
        service.outage = CatalogOutage(failures: 2)
        let model = HomeViewModel(scope: .movie, service: service, retryDelays: [.zero])
        await model.loadIfNeeded()
        #expect(model.state.isFailure)
        await model.retry()
        #expect(model.state == .loaded)
    }

    /// Production, 2026-11-26: one list answered and the page still read « Catalogue indisponible ».
    @Test func oneAnsweringListIsEnoughForAHome() async {
        var service = StubService()
        service.failingCatalogs = ["movie/top"]
        service.catalogs["movie/Action"] = [movie("a1"), movie("a2")]
        let model = HomeViewModel(scope: .movie, service: service, retryDelays: [])
        await model.load()
        #expect(model.state == .loaded)
        #expect(model.shelves.map(\.title) == ["Action"])
        #expect(model.billboard != nil)
    }

    /// Production, 2026-11-27 to 12-13: a third of the installs got the reduced trending home and kept it all session.
    @Test func aReducedHomeBecomesTheFullHomeOnceTheCatalogsAnswer() async {
        var service = StubService()
        service.catalogs["movie/top"] = [movie("p1"), movie("p2")]
        service.trending["movie/week"] = [movie("w1")]
        service.outage = CatalogOutage(failures: 2)
        let model = HomeViewModel(scope: .movie, service: service, retryDelays: [.zero], appState: { "a" })
        await model.loadIfNeeded()
        #expect(model.degradedCode?.hasPrefix("fb:o0m0e") == true)
        #expect(model.shelves.map(\.title).contains("Films populaires") == false)

        await model.upgradeIfDegraded()
        #expect(model.degradedCode == nil)
        #expect(model.recoveryCode?.hasPrefix("up:ok:t") == true)
        #expect(model.top10.map(\.id) == ["p1", "p2"])
        #expect(model.state == .loaded)
    }

    @Test func aFailedUpgradeKeepsTheReducedHomeAndSaysWhy() async {
        var service = StubService()
        service.failingCatalogs = ["*"]
        service.trending["movie/week"] = [movie("w1")]
        let model = HomeViewModel(scope: .movie, service: service, retryDelays: [], appState: { "b" })
        await model.loadIfNeeded()
        await model.upgradeIfDegraded()
        #expect(model.degradedCode != nil)
        #expect(model.top10.map(\.id) == ["w1"])
        #expect(model.recoveryCode?.hasPrefix("up:o0m0e") == true)
        #expect(model.recoveryCode?.contains("b:other") == true)
    }

    @Test func diagnosticCountsAnswersMissingAndErrorsWithinTheWorkerLimit() {
        let results: [Result<[MediaItem], Error>] = [.success([]), .failure(HomeViewModel.MissingCatalogAnswer()),
                                                     .failure(URLError(.timedOut))]
        #expect(HomeViewModel.diagnostic(results: results, seconds: 4, appState: "b") == "o1m1e1t4b:missing")
        let worst = Array(repeating: Result<[MediaItem], Error>.failure(HomeViewModel.MissingCatalogAnswer()), count: 13)
        let code = HomeViewModel.reportable("fb:" + HomeViewModel.diagnostic(results: worst, seconds: 999, appState: "a"))
        #expect(code == "fb:o0m13e0t999a:missing")
        #expect(code.range(of: "^[a-z0-9:_-]{1,24}$", options: .regularExpression) != nil)
    }

    @Test func tmdbFallbackHostKeepsPathAndQuery() throws {
        let url = try #require(URL(string: "https://api.themoviedb.org/3/discover/movie?api_key=k&language=fr-FR"))
        #expect(TMDBService.fallbackURL(for: url)?.absoluteString == "https://api.tmdb.org/3/discover/movie?api_key=k&language=fr-FR")
        #expect(TMDBService.fallbackURL(for: try #require(URL(string: "https://image.tmdb.org/t/p/w500/a.jpg"))) == nil)
    }

    @Test func everyHomeRowMapsToATMDBQueryAndHasAUniqueTitle() {
        for scope in [nil, MediaType.movie, .series] {
            let plan = HomeViewModel.plan(for: scope)
            for spec in plan.rows {
                #expect(TMDBService.catalogQuery(spec.genre, type: spec.type) != nil, "\(spec.genre ?? "")")
            }
            let titles = [plan.trendingTitle] + plan.rows.map(\.title)
            #expect(Set(titles).count == titles.count)
        }
    }

    @Test func top10IsTodaysTrendingAndRowsKeepTheirOwnType() async {
        var service = StubService()
        service.trending["movie/day"] = (0..<12).map { movie("d\($0)") }
        service.catalogs["movie/top"] = [movie("d0"), movie("p1"), movie("p2")]
        // A series slipped into a film row is dropped.
        service.catalogs["movie/Action"] = [movie("a1"), show("s1")]
        let model = HomeViewModel(scope: .movie, service: service)
        await model.loadIfNeeded()
        #expect(model.top10.map(\.id) == (0..<10).map { "d\($0)" })
        #expect(model.shelves.first { $0.title == "Films populaires" }?.items.map(\.id) == ["p1", "p2"])
        #expect(model.shelves.first { $0.title == "Action" }?.items.map(\.id) == ["a1"])
    }

    @Test func catalogQueriesForCuratedLists() {
        let now = Date(timeIntervalSince1970: 1_790_000_000) // 2026-09-21
        let tv = TMDBService.catalogQuery(nil, type: .series, now: now)
        #expect(tv?["without_genres"] == TMDBService.excludedTVGenres)
        #expect(TMDBService.catalogQuery(nil, type: .movie, now: now)?["without_genres"] == nil)
        let recent = TMDBService.catalogQuery("list:recent", type: .movie, now: now)
        #expect(recent?["primary_release_date.lte"] == "2026-09-21")
        #expect(recent?["primary_release_date.gte"] == "2025-09-21")
        #expect(TMDBService.catalogQuery("list:anime", type: .series, now: now)?["with_original_language"] == "ja")
        #expect(TMDBService.catalogQuery("list:anime", type: .movie, now: now) == nil)
        #expect(TMDBService.catalogQuery("Nope", type: .movie, now: now) == nil)
    }
}

@MainActor
struct DetailViewModelTests {
    @Test func opensResumeSeasonAndOrdersSpecialsLast() async {
        var service = StubService()
        service.details["tt1"] = MediaDetail(id: "tt1", name: "S", type: .series, genres: ["Drama"],
                                             videos: [episode(0, 1), episode(1, 1), episode(2, 2), episode(2, 1)])
        service.catalogs["series/Drama"] = [show("tt1"), show("tt2")]
        let model = DetailViewModel(item: show("tt1"), service: service)
        await model.loadIfNeeded(resumeSeason: 2)
        #expect(model.seasons == [1, 2, 0])
        #expect(model.selectedSeason == 2)
        #expect(model.episodesInSelectedSeason.map(\.episodeNumber) == [1, 2])
        #expect(model.similar.map(\.id) == ["tt2"])
        #expect(DetailViewModel.seasonLabel(0) == "Spéciaux")
    }

    @Test func aSagaSeasonCardOpensItsSeasonOverTheOneBeingWatched() async {
        var service = StubService()
        service.details["tt1"] = MediaDetail(id: "tt1", name: "S", type: .series, genres: ["Drama"],
                                             videos: [episode(1, 1), episode(2, 1), episode(3, 1)])
        let model = DetailViewModel(item: show("tt1"), season: 3, service: service)
        await model.loadIfNeeded(resumeSeason: 1)
        #expect(model.selectedSeason == 3)
        // A season the series does not have falls back to the usual choice.
        let missing = DetailViewModel(item: show("tt1"), season: 9, service: service)
        await missing.loadIfNeeded(resumeSeason: 2)
        #expect(missing.selectedSeason == 2)
    }

    @Test func listsDirectorsBeforeCastAndPrefersRecommendations() async {
        var service = StubService()
        let nolan = CastMember(id: "525", name: "Christopher Nolan", character: "Réalisation")
        service.details["tt1"] = MediaDetail(
            id: "tt1", name: "F", type: .movie, genres: ["Drama"],
            castMembers: [CastMember(id: "1", name: "A"), CastMember(id: "525", name: "Christopher Nolan", character: "Cameo")],
            directors: [nolan], recommendations: [show("tt1"), show("tt9")])
        service.catalogs["movie/Drama"] = [show("tt2")]
        let model = DetailViewModel(item: MediaItem(id: "tt1", name: "F", type: .movie), service: service)
        await model.loadIfNeeded(resumeSeason: nil)
        #expect(model.people.map(\.id) == ["525", "1"])
        #expect(model.people.first?.character == "Réalisation")
        #expect(model.similar.map(\.id) == ["tt9"])
    }

    /// Trailers open in the YouTube app; Plaid never streams them itself.
    @Test func trailerOpensInTheYouTubeApp() async {
        var service = StubService()
        service.details["tt7"] = MediaDetail(id: "tt7", name: "Film", type: .movie)
        service.trailerKeys["tt7"] = "abc123"
        let model = DetailViewModel(item: movie("tt7"), service: service)
        await model.loadIfNeeded(resumeSeason: nil)
        #expect(model.trailerURL?.absoluteString == "youtube://watch/abc123")

        let none = DetailViewModel(item: movie("tt8"), service: StubService())
        #expect(none.trailerURL == nil)
    }

    @Test func availabilityDetectsExtensionNoticesAndPlayableStreams() async {
        var service = StubService()
        let notice = StreamItem(name: "StreamFusion", title: "2 sources mais aucune qui passe vos filtres")
        service.streams["tt99"] = [notice]

        let unavailableModel = DetailViewModel(item: movie("tt99", "Model Citizen"), service: service)
        await unavailableModel.checkAvailability(extensions: ["https://extension.test"], targetVideoID: nil, device: .all)
        #expect(unavailableModel.availability == .unavailable(notices: ["2 sources mais aucune qui passe vos filtres"], totalCount: 1))
        #expect(!unavailableModel.availability.hasPlayableStream)
        #expect(unavailableModel.prefetchedStreams(for: "tt99")?.count == 1)

        service.streams["tt100"] = [notice, stream("RD+", url: "https://cdn/movie.mkv")]
        let availableModel = DetailViewModel(item: movie("tt100", "Playable"), service: service)
        await availableModel.checkAvailability(extensions: ["https://extension.test"], targetVideoID: nil, device: .all)
        #expect(availableModel.availability == .available(playableCount: 1, totalCount: 2))
        #expect(availableModel.availability.hasPlayableStream)

        // Stub still returns playable streams; empty extensions no longer short-circuit.
        await availableModel.checkAvailability(extensions: [], targetVideoID: nil, device: .all)
        #expect(availableModel.availability == .available(playableCount: 1, totalCount: 2))

        let bare = DetailViewModel(item: movie("tt-bare"), service: StubService())
        await bare.checkAvailability(extensions: [], targetVideoID: nil, device: .all)
        #expect(bare.availability == .noExtensions)
    }
}

struct StreamAvailabilityTests {
    @Test func playbackIsOfferedUntilTheCheckFindsNothing() {
        #expect(StreamAvailability.idle.offersPlayback)
        #expect(StreamAvailability.checking.offersPlayback)
        #expect(StreamAvailability.available(playableCount: 1, totalCount: 2).offersPlayback)
        #expect(!StreamAvailability.unavailable(notices: [], totalCount: 0).offersPlayback)
        #expect(!StreamAvailability.noExtensions.offersPlayback)
    }
}

@MainActor
struct StreamsViewModelTests {
    @Test func filtersOutUnplayableEntriesByDefaultAndAllowsShowingAll() async {
        var service = StubService()
        let playable = stream("RD+", url: "https://cdn/ok.mp4")
        let torrent = stream("Source A", url: nil, infoHash: "abc")
        let notice = StreamItem(name: "StreamFusion", title: "2 sources mais aucune qui passe vos filtres")
        service.streams["tt1"] = [notice, torrent, playable]

        let model = StreamsViewModel(service: service)
        await model.load(type: .movie, videoID: "tt1", extensions: ["https://extension.test"])

        #expect(model.playableCount == 1)
        #expect(model.displayedStreams.map(\.id) == [playable.id])
        #expect(model.noticeSummary == "2 sources mais aucune qui passe vos filtres")

        model.filter = .all
        #expect(model.displayedStreams.count == 3)
        #expect(model.rows.map(\.id) == [playable.id])
    }

    @Test func offersFacetsThatSplitTheListAndRecommendsTheBest() async {
        var service = StubService()
        service.streams["tt1"] = [
            stream("[RD+] T", "Movie 1080p BluRay\n👤 3 💾 2 GB ⚙️ X", url: "https://a"),
            stream("[RD+] T", "Movie 2160p MULTi VFF HDR\n👤 3 💾 18 GB ⚙️ X", url: "https://b"),
            stream("[RD+] T", "Movie 1080p WEB\n👤 3 💾 4.5 GB ⚙️ X", url: "https://c"),
        ]
        let model = StreamsViewModel(service: service, device: .all)
        await model.load(type: .movie, videoID: "tt1", extensions: ["https://extension.test"])

        #expect(model.facets.map(\.facet) == [.all, .resolution(.uhd), .resolution(.fullHD), .french])
        #expect(model.recommendedID == "https://b")
        #expect(model.sizeFraction(model.rows[0]) == 1)
        model.facet = .resolution(.fullHD)
        #expect(model.visibleRows.map(\.id) == ["https://a", "https://c"])
    }

    @Test func prefetchedStreamsSkipTheNetwork() async {
        let model = StreamsViewModel(service: StubService(), initialStreams: [stream("[RD+] T", "Movie 1080p", url: "https://a")])
        await model.load(type: .movie, videoID: "tt1", extensions: [])
        #expect(model.state == .loaded)
        #expect(model.rows.count == 1)
    }
}

@MainActor
struct SearchViewModelTests {
    @Test func searchesBothTypesAndClearsOnEmptyQuery() async {
        var service = StubService()
        service.searchResults = [.movie: [movie("m", "Dune")], .series: [show("s", "Dune: Prophecy"), show("x", "Other")]]
        let model = SearchViewModel(service: service, debounce: .zero)
        model.query = "dune"
        await model.waitForPendingSearch()
        #expect(model.movies.map(\.id) == ["m"])
        #expect(model.series.map(\.id) == ["s"])
        // Films first, then series: one row each.
        #expect(model.sections == [.movies, .series])
        model.query = "  "
        #expect(!model.hasResults)
        #expect(model.state == .idle)
    }

    @Test func aMisspeltQueryShowsWhatItMeantAndCanBeSearchedAsTyped() async {
        var service = StubService()
        service.searchResults = [.movie: [movie("sm", "Spider-Man"), movie("odd", "Spiederman, le pastiche")]]
        service.corrections = ["spiederman": "Spider-Man"]
        let model = SearchViewModel(service: service, debounce: .zero)
        model.query = "spiederman"
        await model.waitForPendingSearch()
        #expect(model.results.correctedQuery == "Spider-Man")
        #expect(model.movies.map(\.id) == ["sm"])
        // « Rechercher « spiederman » »: the typed text, uncorrected.
        model.searchAsTyped()
        await model.waitForPendingSearch()
        #expect(model.results.correctedQuery == nil)
        #expect(model.movies.map(\.id) == ["odd"])
        // A new query corrects again.
        model.query = "spiederman "
        await model.waitForPendingSearch()
        #expect(model.results.correctedQuery == "Spider-Man")
    }

    @Test func rowsPutFilmsAndSeriesFirstThenEveryOtherKind() async {
        var service = StubService()
        let nolan = CastMember(id: "525", name: "Christopher Nolan")
        let studio = BrandHub(id: "s", name: "Syncopy", subtitle: "Studio", category: .studio, querySource: .company(9996),
                              type: .movie, accentColorHex: "#FFFFFF", systemSymbol: "building.2")
        service.fullResults = SearchResults(
            titles: [show("s", "Nolan Show"), movie("m", "Nolan Film")],
            people: [SearchPerson(member: nolan, department: "Directing")],
            studios: [studio],
            spotlight: .init(title: "Réalisé par Christopher Nolan", person: nolan, works: [movie("w", "Inception")])
        )
        let model = SearchViewModel(service: service, debounce: .zero)
        model.query = "christopher nolan"
        await model.waitForPendingSearch()
        #expect(model.sections == [.movies, .series, .spotlight, .people, .studios])
        // « Voir tout » of the films searches the same query, page by page.
        #expect(model.seeAll(.movie).querySource == .search("christopher nolan"))
        #expect(model.seeAll(.series).name == "Séries")
    }

    @Test func seeAllAnswersTheCorrectedQuery() async {
        var service = StubService()
        service.searchResults = [.movie: [movie("sm", "Spider-Man")]]
        service.corrections = ["spiederman": "Spider-Man"]
        let model = SearchViewModel(service: service, debounce: .zero)
        model.query = "spiederman"
        await model.waitForPendingSearch()
        #expect(model.seeAll(.movie).querySource == .search("Spider-Man"))
    }

    @Test func newerQueryWins() async {
        var service = StubService()
        service.searchResults = [.movie: [movie("1", "Alien"), movie("2", "Aliens")]]
        let model = SearchViewModel(service: service, debounce: .milliseconds(50))
        model.query = "alien"
        model.query = "aliens"
        await model.waitForPendingSearch()
        #expect(model.movies.map(\.id) == ["2"])
    }
}

@MainActor
struct CancellationTests {
    @Test func cancellingTheViewTaskDoesNotAbortTheLoad() async {
        var service = StubService()
        service.catalogs["movie/top"] = [movie("m1")]
        let model = HomeViewModel(scope: .movie, service: service)
        let viewTask = Task { await model.loadIfNeeded() }
        viewTask.cancel()
        await viewTask.value
        await model.loadIfNeeded()
        #expect(model.state == .loaded)
        #expect(model.top10.map(\.id) == ["m1"])
    }
}

@MainActor
struct DetailBackdropTests {
    @Test func titlePageKeepsTheBackdropItOpenedWith() {
        let withImage = MediaItem(id: "tmdb:1", name: "A", type: .movie, background: "https://image.tmdb.org/t/p/w1280/a.jpg")
        #expect(DetailViewModel(item: withImage, service: StubService()).backdropURL?.absoluteString == "https://image.tmdb.org/t/p/w1280/a.jpg")
        let bare = MediaItem(id: "tt1", name: "B", type: .movie)
        #expect(DetailViewModel(item: bare, service: StubService()).backdropURL == bare.backgroundURL)
    }
}

struct ReportTests {
    @Test func bodyCarriesWhatTheServerReads() {
        var report = Report(kind: .idea, message: "Un mode enfant", wantsReply: true)
        report.appVersion = "1.1 (42)"
        report.device = "iPad Air"
        report.os = "27.2"
        let body = report.body(platform: "ios")
        #expect(body["kind"] as? String == "idea")
        #expect(body["message"] as? String == "Un mode enfant")
        #expect(body["wantsReply"] as? Bool == true)
        #expect(body["appVersion"] as? String == "1.1 (42)")
        #expect(body["frames"] == nil)
    }

    private func tree(depth: Int) -> Data {
        var frame: [String: Any] = ["binaryName": "dyld", "offsetIntoBinaryTextSegment": depth]
        for index in stride(from: depth - 1, through: 1, by: -1) {
            frame = ["binaryName": index == 1 ? "PlaidMobile" : "UIKitCore", "offsetIntoBinaryTextSegment": index, "subFrames": [frame]]
        }
        let stacks: [[String: Any]] = [
            ["threadAttributed": false, "callStackRootFrames": [["binaryName": "other", "offsetIntoBinaryTextSegment": 9]]],
            ["threadAttributed": true, "callStackRootFrames": [frame]]
        ]
        return try! JSONSerialization.data(withJSONObject: ["callStacks": stacks])
    }

    @Test func crashFramesFollowTheCrashedThread() {
        #expect(Report.frames(fromCallStackTree: tree(depth: 3)) == ["PlaidMobile +0x1", "UIKitCore +0x2", "dyld +0x3"])
        #expect(Report.frames(fromCallStackTree: Data("nope".utf8)).isEmpty)
    }

    @Test func aLongCrashStackKeepsBothEnds() {
        let frames = Report.frames(fromCallStackTree: tree(depth: 40))
        #expect(frames.count == Report.maxFrames)
        #expect(frames.first == "PlaidMobile +0x1")
        #expect(frames.last == "dyld +0x28")
        #expect(frames.contains("…"))
    }
}

@MainActor
struct FunnelEventTests {
    @Test func aStepIsReportedOncePerInstall() throws {
        let name = "funnel-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        #expect(!defaults.bool(forKey: "plaid.event.first-play"))
        // An unreachable address: the test must not count anything on the real server.
        let auth = AuthService.shared
        let saved = auth.apiBaseURL
        auth.apiBaseURL = "http://127.0.0.1:9"
        defer { auth.apiBaseURL = saved }
        auth.reportOnce(.firstPlay, defaults: defaults)
        #expect(defaults.bool(forKey: "plaid.event.first-play"))
        #expect(AuthService.AppEvent.playFailed.rawValue == "play-failed")
    }

    @Test func dayActiveIsCountedOncePerLocalDay() throws {
        let name = "daily-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        let afternoon = Date(timeIntervalSince1970: 1_797_000_000) // 2026-12-11 15:40 in Paris
        let claim = { (date: Date) in
            AuthService.claimDay(for: .dayActive, now: date, defaults: defaults, calendar: calendar)
        }
        #expect(claim(afternoon))
        #expect(!claim(afternoon.addingTimeInterval(3 * 3600)))
        #expect(claim(afternoon.addingTimeInterval(12 * 3600)))
        #expect(AuthService.AppEvent.dayActive.rawValue == "day-active")
    }

    @Test func theInstallIdIsDrawnOnceAndKept() throws {
        let name = "install-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let first = AuthService.installID(defaults: defaults)
        #expect(first.count == 36 && first == first.lowercased())
        #expect(AuthService.installID(defaults: defaults) == first)
    }
}

@MainActor
struct HomeRecoveryTests {
    @Test func aFailedHomeKnowsWhyAndCountsItsFailures() async {
        var service = StubService()
        service.failingCatalogs = ["*"]
        let model = HomeViewModel(scope: .movie, service: service, retryDelays: [], appState: { "a" })
        await model.loadIfNeeded()
        #expect(model.failureCount == 1)
        let catalogs = HomeViewModel.plan(for: .movie).rows.count + 1
        #expect(model.failureCode.hasPrefix("o0m0e\(catalogs)t")) // every catalog failed
        #expect(model.failureCode.hasSuffix("a:other"))
        await model.retry()
        #expect(model.failureCount == 2)
    }

    @Test func failureCodesNameTheCause() {
        #expect(HomeViewModel.code(for: URLError(.notConnectedToInternet)) == "url:-1009")
        #expect(HomeViewModel.code(for: TMDBService.HTTPError(status: 429)) == "http:429")
        #expect(HomeViewModel.code(for: HomeViewModel.MissingCatalogAnswer()) == "missing")
    }

    /// Which host failed and the system's own error, in what the Worker keeps (24 characters at most).
    @Test func aNetworkFailureNamesItsHostAndUnderlyingError() {
        let underlying = NSError(domain: kCFErrorDomainCFNetwork as String, code: -1005)
        let alternate = URLError(.unknown, userInfo: [NSURLErrorFailingURLErrorKey: URL(string: "https://api.tmdb.org/3/discover/movie")!,
                                                      NSUnderlyingErrorKey: underlying])
        #expect(HomeViewModel.code(for: alternate) == "url:-1:a:c-1005")
        let main = URLError(.timedOut, userInfo: [NSURLErrorFailingURLErrorKey: URL(string: "https://api.themoviedb.org/3/x")!])
        #expect(HomeViewModel.code(for: main) == "url:-1001:m")
        let longest = HomeViewModel.reportable("fb:url:-1001:a:c-72000:f14")
        #expect(longest.count == 24 && longest.wholeMatch(of: /[a-z0-9:_-]{1,24}/) != nil)
    }

    @Test func automaticRetriesSlowDown() {
        #expect((1...6).map { HomeViewModel.retryDelay(afterFailures: $0) } == [5, 10, 20, 30, 30, 30].map { Duration.seconds($0) })
    }
}

@MainActor
struct HomeFallbackTests {
    @Test func emptyCatalogsFallBackToTheWeeksTrends() async {
        var service = StubService()
        service.trending["movie/week"] = (0..<14).map { movie("w\($0)") }
        let model = HomeViewModel(scope: .movie, service: service, retryDelays: [])
        await model.loadIfNeeded()
        #expect(model.state == .loaded)
        #expect(model.top10.count == 10)
        #expect(model.shelves.map(\.title) == ["Tendances de la semaine"])
        #expect(model.degradedCode?.hasPrefix("fb:o\(HomeViewModel.plan(for: .movie).rows.count + 1)m0e0t") == true)
        #expect(model.degradedCode?.hasSuffix(":n0i0") == true)
        #expect(model.failureCount == 0)
    }

    @Test func withoutTrendsTheEmptyReasonSaysWhatCameBack() async {
        let model = HomeViewModel(scope: .series, service: StubService(), retryDelays: [])
        await model.loadIfNeeded()
        #expect(model.state.isFailure)
        #expect(model.failureCode.hasPrefix("o"))
        #expect(model.failureCode.hasSuffix(":n0i0"))
        #expect(model.failureCode.count <= 24)
    }
}

struct CastTests {
    private func device(_ id: String, _ name: String, model: String?, castAgo: TimeInterval?, current: Bool = false, now: Date) -> DeviceSession {
        let json: [String: Any?] = ["id": id, "name": name, "model": model, "kind": "tv", "lastSeenAtMs": now.timeIntervalSince1970 * 1000,
                                    "castSeenAtMs": castAgo.map { (now.timeIntervalSince1970 - $0) * 1000 }, "isCurrent": current]
        return try! JSONDecoder().decode(DeviceSession.self, from: JSONSerialization.data(withJSONObject: json.compactMapValues { $0 }))
    }

    @Test func onlyOtherScreensThatCanReceiveAreTargetsOpenOnesFirst() {
        let now = Date()
        let devices = [
            device("1", "Chambre", model: "Apple TV HD", castAgo: 3600, now: now),
            device("2", "Salon", model: "Apple TV 4K (3rd generation)", castAgo: 10, now: now),
            device("3", "Cuisine", model: "Apple TV HD", castAgo: nil, now: now), // older Plaid: cannot receive
            device("5", "Bureau", model: "Apple TV 4K (2nd generation)", castAgo: 5, current: true, now: now),
        ]
        let targets = CastTarget.targets(from: devices, now: now)
        #expect(targets.map(\.name) == ["Salon", "Chambre"])
        #expect(targets.map(\.isOpen) == [true, false])
        #expect(targets.map(\.model) == ["Apple TV 4K (3rd generation)", "Apple TV HD"])
    }

    @Test func onlyAsManyScreensOfAModelAsThisWiFiHasAreInReachTheLatestFirst() {
        let now = Date()
        let gen3 = "Apple TV 4K (3e génération)"
        let targets = CastTarget.targets(from: [
            device("old install", "Ancienne", model: gen3, castAgo: 86_400, now: now),
            device("here", "Chambre", model: gen3, castAgo: 3600, now: now),
            device("named after its model", gen3, model: gen3, castAgo: 90_000, now: now),
            device("other home", "Campagne", model: "Apple TV HD", castAgo: 10, now: now),
        ], now: now)
        #expect(CastTarget.inReach(targets, nearbyModels: [gen3]).map(\.id) == ["here"])
        #expect(CastTarget.inReach(targets, nearbyModels: [gen3, gen3, gen3]).count == 3)
        #expect(CastTarget.inReach(targets, nearbyModels: []).isEmpty)
    }

    @Test func aHandOverStartsAFewSecondsBackAndRoundTrips() throws {
        let request = CastRequest(item: MediaItem(id: "tmdb:1", name: "F", type: .movie), video: nil,
                                  stream: StreamItem(name: "Ext", url: "https://x/y.mkv"), position: 3,
                                  audioTitle: "Français", subtitlesOff: true)
        #expect(request.startPosition == 0)
        #expect(CastRequest(item: request.item, video: nil, stream: request.stream, position: 600).startPosition == 595)
        let decoded = try JSONDecoder().decode(CastRequest.self, from: JSONEncoder().encode(request))
        #expect(decoded == request)
    }

    /// ADR 0084: the phone keeps its player until the screen really plays; a screen built before never answers.
    @Test func thePhoneFollowsAHandOverUntilTheScreenPlays() {
        func next(_ status: String, _ outcome: String? = nil, message: String? = nil, waited: TimeInterval = 5,
                  sincePickUp: TimeInterval? = nil) -> CastFollowUp {
            CastFollowUp.next(CastStatus(status: status, outcome: outcome, message: message), waited: waited, sincePickUp: sincePickUp)
        }
        #expect(next("waiting") == .keepWaiting)
        #expect(next("waiting", waited: 120) == .noAnswer)
        #expect(next("expired") == .noAnswer)
        #expect(next("unknown") == .keepWaiting)
        #expect(next("playing", sincePickUp: 2) == .keepWaiting)
        #expect(next("playing", "started", sincePickUp: 2) == .handedOver)
        #expect(next("playing", "failed", message: "Lien expiré", sincePickUp: 2) == .failed("Lien expiré"))
        #expect(next("playing", "failed", sincePickUp: 2) == .failed("Lecture impossible."))
        #expect(next("playing", waited: 200, sincePickUp: 45) == .handedOver) // an older Apple TV build
    }

    @Test func theServerIdOfAHandOverIsRead() throws {
        let json = #"{"id":"c1","item":{"id":"tmdb:1","name":"F","type":"movie"},"stream":{"url":"https://x/y.mkv"},"position":3}"#
        #expect(try JSONDecoder().decode(CastRequest.self, from: Data(json.utf8)).id == "c1")
    }
}

struct NoExtensionWallTests {
    @Test func theWallIsReportedOncePerInstall() throws {
        let defaults = try #require(UserDefaults(suiteName: "no-extension-wall-\(UUID().uuidString)"))
        #expect(NoExtensionWallReport.claimFirstReport(defaults: defaults))
        #expect(!NoExtensionWallReport.claimFirstReport(defaults: defaults))
        #expect(NoExtensionWallReport.code.range(of: "^[a-z0-9:_-]{1,24}$", options: .regularExpression) != nil)
    }
}
