import Foundation
import Observation
import UIKit

/// A catalog request rendered as one row.
struct CatalogSpec: Hashable {
    let title: String
    let type: MediaType
    let genre: String?
}

struct Shelf: Identifiable, Equatable {
    let title: String
    let items: [MediaItem]
    var id: String { title }
}

@MainActor
@Observable
final class HomeViewModel {
    let scope: MediaType?
    private(set) var state: LoadState = .idle
    /// How many loads have failed in a row, and why the last one did ("url:-1009", "http:429"): the home tries again
    /// by itself and tells the Worker, so a failure in the field can be explained (ADR 0057).
    private(set) var failureCount = 0
    private(set) var failureCode = ""
    /// Set when the catalogs failed but TMDB's trending list filled the home instead: "fb:" and the reason.
    /// Cleared once the catalogs answer again and the full home replaces the reduced one (ADR 0091).
    private(set) var degradedCode: String?
    /// How the last attempt to replace a reduced home went: "up:ok:t…" or "up:" and the diagnostic (ADR 0091).
    private(set) var recoveryCode: String?
    private(set) var billboard: MediaItem?
    private(set) var top10: [MediaItem] = []
    private(set) var shelves: [Shelf] = []

    // MARK: - Catégories enrichies (TMDB & Palmarès)
    private(set) var nowPlaying: [MediaItem] = []
    private(set) var sagas: [SagaCollection] = []
    private(set) var awardedMovies: [AwardedMediaEntry] = []
    private(set) var awardedSeries: [AwardedMediaEntry] = []

    var moviePlatforms: [BrandHub] { BrandHub.moviePlatforms }
    var movieStudios: [BrandHub] { BrandHub.movieStudios }
    var seriesPlatforms: [BrandHub] { BrandHub.seriesPlatforms }
    var seriesNetworks: [BrandHub] { BrandHub.seriesNetworks }

    @ObservationIgnored private let service: MediaProviding
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// Pauses before each new attempt when every catalog failed: a network that drops for a moment at launch
    /// must not leave the home on an error (App Review rejected iPhone 1.0 for exactly that).
    @ObservationIgnored private let retryDelays: [Duration]
    /// The app's state as a letter for the diagnostic: « a » active, « i » inactive, « b » background.
    @ObservationIgnored private let appState: @MainActor () -> String
    @ObservationIgnored private var isUpgrading = false
    /// When the first home of this launch was created: the diagnostic says how long after it the catalogs failed.
    private static let launchedAt = Date()

    /// Where the page's last lists are kept; nil (tests, measures) loads from the catalogs only.
    @ObservationIgnored private let snapshots: HomeSnapshotStore?

    init(scope: MediaType?, service: MediaProviding = MediaService(), retryDelays: [Duration] = [.seconds(1), .seconds(3)],
         appState: @escaping @MainActor () -> String = HomeViewModel.currentAppState, snapshots: HomeSnapshotStore? = nil) {
        _ = Self.launchedAt
        self.snapshots = snapshots
        self.scope = scope
        self.service = service
        self.retryDelays = retryDelays
        self.appState = appState
    }

    static func currentAppState() -> String {
        switch UIApplication.shared.applicationState {
        case .active: "a"
        case .inactive: "i"
        default: "b"
        }
    }

    var top10Title: String {
        switch scope {
        case .series: return "Top 10 des séries aujourd'hui"
        case .movie, nil: return "Top 10 des films aujourd'hui"
        }
    }

    /// Catalogs load once per session; switching tabs does not refetch.
    /// The load runs in a task owned by the model: tvOS tab views appear/disappear at launch and
    /// would otherwise cancel the requests half-way.
    func loadIfNeeded() async {
        if state == .idle { loadTask = Task { await load() } }
        await loadTask?.value
    }

    /// After a failed load: the error screen's « Réessayer », or the app coming back to the foreground.
    func retry() async {
        guard state.isFailure else { return }
        state = .idle
        await loadIfNeeded()
    }

    func load() async {
        state = .loading
        let plan = Self.plan(for: scope)
        let specs = [plan.top] + plan.rows
        // The page of the last launch first, when it is less than a day old: the viewer browses at once, and the
        // catalogs' answer replaces it a moment later (ADR 0100).
        let language = AppPreferences.shared.metadataLanguage
        let rowTitles = specs.map(\.title)
        var showsSavedPage = false
        if let saved = snapshots?.read(scope: scope, language: language, rows: rowTitles) {
            fill(lists: saved.lists, plan: plan, daily: saved.daily)
            state = .loaded
            showsSavedPage = true
            prefetchArtwork(top10: top10, shelves: shelves)
        }
        // "Top 10 aujourd'hui" starts with the catalogs instead of after them: one round trip less before the page.
        async let dailyTrending = service.fetchTrending(type: plan.top.type, period: "day",
                                                        language: AppPreferences.shared.metadataLanguage)
        var results = await fetchCatalogs(specs)
        for delay in retryDelays where !results.contains(where: Self.hasItems) {
            try? await Task.sleep(for: delay)
            results = await fetchCatalogs(specs)
        }

        let lists = Self.lists(specs: specs, results: results)
        guard lists.contains(where: { !$0.isEmpty }) else {
            // The saved page stays: better than an error screen or a reduced home.
            if showsSavedPage { return }
            let reason = diagnostic(results)
            // Another TMDB endpoint before any error screen: a reviewer must never land on one.
            if await loadTrendingFallback(type: plan.top.type) {
                degradedCode = Self.reportable("fb:" + reason)
                return
            }
            failureCode = Self.reportable(reason)
            failureCount += 1
            let firstError = results.compactMap { if case .failure(let error) = $0 { return error } else { return nil } }.first
            state = firstError.map(LoadState.failure) ?? .failed("Catalogue indisponible.")
            return
        }
        failureCount = 0
        let daily = await dailyTrending
        fill(lists: lists, plan: plan, daily: daily)
        state = .loaded
        snapshots?.write(scope: scope, language: language, rows: rowTitles, lists: lists, daily: daily)
        prefetchArtwork(top10: top10, shelves: shelves)
        await loadEnrichedDiscovery()
    }

    /// A home filled from the trending list asks the catalogs again (after a pause, and each time the app comes back
    /// to the foreground): the full home replaces the reduced one as soon as one catalog answers (ADR 0091).
    func upgradeIfDegraded() async {
        guard degradedCode != nil, !isUpgrading else { return }
        isUpgrading = true
        defer { isUpgrading = false }
        let plan = Self.plan(for: scope)
        let specs = [plan.top] + plan.rows
        async let dailyTrending = service.fetchTrending(type: plan.top.type, period: "day",
                                                        language: AppPreferences.shared.metadataLanguage)
        let results = await fetchCatalogs(specs)
        let lists = Self.lists(specs: specs, results: results)
        guard lists.contains(where: { !$0.isEmpty }) else {
            recoveryCode = Self.reportable("up:" + diagnostic(results))
            return
        }
        fill(lists: lists, plan: plan, daily: await dailyTrending)
        degradedCode = nil
        recoveryCode = "up:ok:t\(secondsSinceLaunch)"
        prefetchArtwork(top10: top10, shelves: shelves)
    }

    /// A row only ever holds its own type: a film in a series row (or the reverse) is dropped, whatever the source sent.
    private static func lists(specs: [CatalogSpec], results: [Result<[MediaItem], Error>]) -> [[MediaItem]] {
        zip(specs, results).map { spec, result in ((try? result.get()) ?? []).filter { $0.type == spec.type } }
    }

    private func fill(lists: [[MediaItem]], plan: (top: CatalogSpec, trendingTitle: String, rows: [CatalogSpec]), daily: [MediaItem]) {
        let top = lists[0]
        // "Top 10 aujourd'hui": TMDB's daily trending list; the most popular titles when it is unavailable.
        let daily = daily.filter { $0.type == plan.top.type }
        top10 = Array((daily.count >= 10 ? daily : top).prefix(10))
        var rows: [Shelf] = []
        // The popular row, minus what the Top 10 already shows.
        let inTop10 = Set(top10.map(\.id))
        let popular = top.filter { !inTop10.contains($0.id) }
        if !popular.isEmpty {
            rows.append(Shelf(title: plan.trendingTitle, items: popular))
        }
        rows += zip(plan.rows, lists.dropFirst())
            .filter { !$0.1.isEmpty }
            .map { Shelf(title: $0.0.title, items: $0.1) }
        shelves = rows
        billboard = Self.pickBillboard(from: top.isEmpty ? rows.first?.items ?? [] : top)
        enrichBillboardIfNeeded()
        if scope == .movie || scope == nil {
            awardedMovies = AwardsService.shared.awardedShowcase(for: .movie, limit: 25)
        }
        if scope == .series || scope == nil {
            awardedSeries = AwardsService.shared.awardedShowcase(for: .series, limit: 25)
        }
    }

    private var secondsSinceLaunch: Int { min(999, Int(Date().timeIntervalSince(Self.launchedAt))) }

    /// Why no catalog filled the home, in the Worker's 24 characters: "o0m13e0t4b:missing".
    private func diagnostic(_ results: [Result<[MediaItem], Error>]) -> String {
        Self.diagnostic(results: results, seconds: secondsSinceLaunch, appState: appState())
    }

    /// `o` catalogs that answered, `m` missing (no answer at all), `e` errors; `t` seconds since launch; the app's
    /// state (a/i/b); then the first error, or `n<lists with titles>i<titles>` when none failed (ADR 0091).
    static func diagnostic(results: [Result<[MediaItem], Error>], seconds: Int, appState: String) -> String {
        let errors = results.compactMap { if case .failure(let error) = $0 { return error } else { return nil } }
        let missing = errors.filter { $0 is MissingCatalogAnswer }.count
        let reason = errors.first.map(code(for:)) ?? emptyCode(results: results)
        return "o\(results.count - errors.count)m\(missing)e\(errors.count - missing)t\(seconds)\(appState):\(reason)"
    }

    /// Seconds before the home tries again by itself after its nth failure in a row: 5, 10, 20, then every 30.
    static func retryDelay(afterFailures count: Int) -> Duration {
        .seconds(min(30, 5 * (1 << max(0, min(count, 4) - 1))))
    }

    /// Every catalog answered without an error and nothing was left: how many answers held titles (`n`) and how many
    /// titles they held before the type filter (`i`, capped at 999), to tell an empty answer from a lost one ("n1i20").
    static func emptyCode(results: [Result<[MediaItem], Error>]) -> String {
        let lists = results.map { (try? $0.get()) ?? [] }
        let titles = lists.reduce(0) { $0 + $1.count }
        return "n\(lists.filter { !$0.isEmpty }.count)i\(min(titles, 999))"
    }

    /// The week's trending titles as a minimal home. Returns false when that list is empty too.
    private func loadTrendingFallback(type: MediaType) async -> Bool {
        let week = await service.fetchTrending(type: type, period: "week", language: AppPreferences.shared.metadataLanguage)
            .filter { $0.type == type }
        guard !week.isEmpty else { return false }
        top10 = Array(week.prefix(10))
        shelves = week.count > 10 ? [Shelf(title: "Tendances de la semaine", items: Array(week.dropFirst(10)))] : []
        billboard = Self.pickBillboard(from: week)
        failureCount = 0
        state = .loaded
        await loadEnrichedDiscovery()
        return true
    }

    /// A short, anonymous reason for a failed load.
    /// "url:-1:a:c-1005": the URL error, the host that gave it (`m` api.themoviedb.org, `a` the alternate host, so
    /// both were tried) and the system's underlying error (`c` CFNetwork, `p` POSIX, `n` NSURL, `o` other).
    /// Production showed only « url:-1 » for 38 homes (2026-11-27 to 12-08, docs/capabilities.md): this tells what failed.
    static func code(for error: Error) -> String {
        if let http = error as? TMDBService.HTTPError { return "http:\(http.status)" }
        if error is MissingCatalogAnswer { return "missing" }
        if let url = error as? URLError {
            var code = "url:\(url.errorCode)"
            if let host = url.failingURL?.host { code += host == TMDBService.fallbackHost ? ":a" : ":m" }
            if let underlying = (url as NSError).userInfo[NSUnderlyingErrorKey] as? NSError {
                code += ":\(domainLetter(underlying.domain))\(underlying.code)"
            }
            return code
        }
        return error is DecodingError ? "decoding" : "other"
    }

    private static func domainLetter(_ domain: String) -> String {
        switch domain {
        case String(kCFErrorDomainCFNetwork): "c"
        case NSPOSIXErrorDomain: "p"
        case NSURLErrorDomain: "n"
        default: "o"
        }
    }

    /// The Worker keeps a code only if it matches `^[a-z0-9:_-]{1,24}$`: anything longer would be dropped whole.
    static func reportable(_ code: String) -> String {
        String(code.lowercased().filter { $0.isLetter && $0.isASCII || $0.isNumber || ":_-".contains($0) }.prefix(24))
    }

    /// A catalog task that never handed its answer back; reported as « missing », not as a network error.
    struct MissingCatalogAnswer: Error {}

    private static func hasItems(_ result: Result<[MediaItem], Error>) -> Bool {
        !((try? result.get()) ?? []).isEmpty
    }

    private func fetchCatalogs(_ specs: [CatalogSpec]) async -> [Result<[MediaItem], Error>] {
        await withTaskGroup(of: (Int, Result<[MediaItem], Error>).self) { group in
            for (index, spec) in specs.enumerated() {
                group.addTask { [service] in
                    do { return (index, .success(try await service.fetchCatalog(type: spec.type, genre: spec.genre))) }
                    catch { return (index, .failure(error)) }
                }
            }
            var collected = [Result<[MediaItem], Error>?](repeating: nil, count: specs.count)
            for await (index, result) in group { collected[index] = result }
            // One answer per spec, in the specs' order: a missing one is that list's failure, never a shift (a shifted
            // series list was compared with the film row's type and the whole page read as empty).
            return collected.map { $0 ?? .failure(MissingCatalogAnswer()) }
        }
    }

    private func loadEnrichedDiscovery() async {
        let lang = AppPreferences.shared.metadataLanguage

        // 2. Pour les films : Actuellement au cinéma
        if scope == .movie || scope == nil {
            let cinema = await service.fetchNowPlaying(language: lang, region: "FR")
            if !cinema.isEmpty { self.nowPlaying = cinema }
        }

        // 3. Sagas incontournables (Films ou Accueil)
        if scope == .movie || scope == nil {
            let sagaIDs = SagaCollection.curatedCollectionIDs
            let loadedSagas = await withTaskGroup(of: (Int, SagaCollection?).self) { group in
                for (index, id) in sagaIDs.enumerated() {
                    group.addTask { [service] in
                        let collection = await service.fetchCollection(collectionID: id, language: lang)
                        return (index, collection)
                    }
                }
                var collected: [Int: SagaCollection] = [:]
                for await (index, col) in group {
                    if let col { collected[index] = col }
                }
                return sagaIDs.indices.compactMap { collected[$0] }
            }
            if !loadedSagas.isEmpty { self.sagas = loadedSagas }
        }
    }

    private func enrichBillboardIfNeeded() {
        guard let picked = billboard else { return }
        Task { [weak self, service] in
            let prefs = AppPreferences.shared
            if let detail = try? await service.fetchDetails(
                type: picked.type,
                id: picked.id,
                language: prefs.metadataLanguage,
                tmdbApiKey: prefs.effectiveTMDBKey
            ) {
                self?.billboard = detail.summary
            }
        }
    }

    /// Decodes the first posters of every row (and the billboard backdrop) before the user scrolls there.
    private func prefetchArtwork(top10: [MediaItem], shelves: [Shelf]) {
        // The first rows only: the rest are far below and would compete with what is on screen.
        let posters = (top10 + shelves.prefix(6).flatMap { $0.items.prefix(10) }).compactMap(\.posterURL)
        let pixel = Theme.Card.posterPixel
        let backdrop = billboard.flatMap(\.backgroundURL)
        Task(priority: .utility) {
            if let backdrop { _ = await ImagePipeline.shared.backdrop(for: backdrop, dimming: 0.3) }
            await ImagePipeline.shared.prefetch(Self.unique(posters), maxPixel: pixel)
        }
    }

    static func unique(_ urls: [URL]) -> [URL] {
        var seen = Set<URL>()
        return urls.filter { seen.insert($0).inserted }
    }

    /// The most popular title that has artwork and a synopsis to show.
    static func pickBillboard(from items: [MediaItem]) -> MediaItem? {
        items.first { $0.background != nil && !($0.description ?? "").isEmpty } ?? items.first
    }

    static func plan(for scope: MediaType?) -> (top: CatalogSpec, trendingTitle: String, rows: [CatalogSpec]) {
        switch scope {
        case nil:
            return (CatalogSpec(title: "Top 10", type: .movie, genre: nil), "Films populaires", [
                CatalogSpec(title: "Séries populaires", type: .series, genre: nil),
                CatalogSpec(title: "Films d'action", type: .movie, genre: "Action"),
                CatalogSpec(title: "Films récents à ne pas manquer", type: .movie, genre: "list:recent"),
                CatalogSpec(title: "Séries comiques", type: .series, genre: "Comedy"),
                CatalogSpec(title: "Cinéma français", type: .movie, genre: "list:french"),
                CatalogSpec(title: "Science-fiction", type: .movie, genre: "Sci-Fi"),
                CatalogSpec(title: "Polars et enquêtes", type: .series, genre: "Crime"),
                CatalogSpec(title: "Les films les mieux notés", type: .movie, genre: "list:topRated"),
                CatalogSpec(title: "Mini-séries", type: .series, genre: "list:miniseries"),
                CatalogSpec(title: "Films d'animation", type: .movie, genre: "Animation"),
                CatalogSpec(title: "Séries coréennes", type: .series, genre: "list:korean"),
                CatalogSpec(title: "Comédies", type: .movie, genre: "Comedy"),
                CatalogSpec(title: "Séries documentaires", type: .series, genre: "Documentary"),
            ])
        case .movie:
            return (CatalogSpec(title: "Top 10", type: .movie, genre: nil), "Films populaires", [
                CatalogSpec(title: "Action", type: .movie, genre: "Action"),
                CatalogSpec(title: "Récents à ne pas manquer", type: .movie, genre: "list:recent"),
                CatalogSpec(title: "Comédies", type: .movie, genre: "Comedy"),
                CatalogSpec(title: "Cinéma français", type: .movie, genre: "list:french"),
                CatalogSpec(title: "Aventure", type: .movie, genre: "Adventure"),
                CatalogSpec(title: "Science-fiction", type: .movie, genre: "Sci-Fi"),
                CatalogSpec(title: "Les mieux notés", type: .movie, genre: "list:topRated"),
                CatalogSpec(title: "Thrillers", type: .movie, genre: "Thriller"),
                CatalogSpec(title: "Policiers", type: .movie, genre: "Crime"),
                CatalogSpec(title: "Horreur", type: .movie, genre: "Horror"),
                CatalogSpec(title: "Romance", type: .movie, genre: "Romance"),
                CatalogSpec(title: "En famille", type: .movie, genre: "Family"),
                CatalogSpec(title: "Animation", type: .movie, genre: "Animation"),
                CatalogSpec(title: "Fantastique", type: .movie, genre: "Fantasy"),
                CatalogSpec(title: "Pépites méconnues", type: .movie, genre: "list:hiddenGems"),
                CatalogSpec(title: "Drames", type: .movie, genre: "Drama"),
                CatalogSpec(title: "Mystère", type: .movie, genre: "Mystery"),
                CatalogSpec(title: "Films historiques", type: .movie, genre: "History"),
                CatalogSpec(title: "Films de guerre", type: .movie, genre: "War"),
                CatalogSpec(title: "Grands classiques", type: .movie, genre: "list:classics"),
                CatalogSpec(title: "Documentaires", type: .movie, genre: "Documentary"),
                CatalogSpec(title: "Westerns", type: .movie, genre: "Western"),
            ])
        case .series:
            return (CatalogSpec(title: "Top 10", type: .series, genre: nil), "Séries populaires", [
                CatalogSpec(title: "Drames", type: .series, genre: "Drama"),
                CatalogSpec(title: "Nouveautés", type: .series, genre: "list:recent"),
                CatalogSpec(title: "Comédies", type: .series, genre: "Comedy"),
                CatalogSpec(title: "Séries françaises", type: .series, genre: "list:french"),
                CatalogSpec(title: "Polars et enquêtes", type: .series, genre: "Crime"),
                CatalogSpec(title: "Science-fiction et fantastique", type: .series, genre: "Sci-Fi"),
                CatalogSpec(title: "Les mieux notées", type: .series, genre: "list:topRated"),
                CatalogSpec(title: "Action et aventure", type: .series, genre: "Action"),
                CatalogSpec(title: "Mini-séries", type: .series, genre: "list:miniseries"),
                CatalogSpec(title: "Mystère", type: .series, genre: "Mystery"),
                CatalogSpec(title: "Séries coréennes", type: .series, genre: "list:korean"),
                CatalogSpec(title: "Anime", type: .series, genre: "list:anime"),
                CatalogSpec(title: "Pépites méconnues", type: .series, genre: "list:hiddenGems"),
                CatalogSpec(title: "Animation", type: .series, genre: "Animation"),
                CatalogSpec(title: "En famille", type: .series, genre: "Family"),
                CatalogSpec(title: "Guerre et politique", type: .series, genre: "War"),
                CatalogSpec(title: "Documentaires", type: .series, genre: "Documentary"),
                CatalogSpec(title: "Télé-réalité", type: .series, genre: "Reality-TV"),
            ])
        }
    }
}
