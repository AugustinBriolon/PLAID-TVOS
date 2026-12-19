import Foundation

public enum MediaServiceError: LocalizedError, Equatable {
    case invalidURL
    case badStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "Adresse invalide."
        case .badStatus(let code): return "Le serveur a répondu avec l'erreur \(code)."
        }
    }
}

/// Network boundary for the TMDB catalog and stream extensions; stubbed in tests.
/// Why one extension gave no streams (ADR 0065). Kept apart so « Lecture impossible » can name the real cause.
public enum ExtensionFailure: Equatable, Sendable {
    case offline, timeout, http(Int), invalid

    init(_ error: Error) {
        if let status = error as? MediaServiceError, case .badStatus(let code) = status {
            self = .http(code)
        } else if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff: self = .offline
            case .timedOut: self = .timeout
            default: self = .invalid
            }
        } else {
            self = .invalid
        }
    }
}

/// What the extensions answered: their streams, and for each one that failed, its host and why.
public struct StreamLookup: Equatable, Sendable {
    public var streams: [StreamItem]
    public var failures: [String: ExtensionFailure]

    public init(streams: [StreamItem], failures: [String: ExtensionFailure] = [:]) {
        self.streams = streams
        self.failures = failures
    }
}

public extension MediaProviding {
    /// Stubs and services that only know `fetchStreams` report no failure.
    func lookUpStreams(type: MediaType, id: String, extensionBaseURLs: [String]) async -> StreamLookup {
        StreamLookup(streams: await fetchStreams(type: type, id: id, extensionBaseURLs: extensionBaseURLs))
    }
}

public protocol MediaProviding: Sendable {
    func fetchCatalog(type: MediaType, genre: String?) async throws -> [MediaItem]
    func searchCatalog(type: MediaType, query: String) async throws -> [MediaItem]
    func fetchDetails(type: MediaType, id: String) async throws -> MediaDetail
    func fetchDetails(type: MediaType, id: String, language: String, tmdbApiKey: String?) async throws -> MediaDetail
    /// Queries every extension in parallel; a failing extension is skipped, not fatal.
    func fetchStreams(type: MediaType, id: String, extensionBaseURLs: [String]) async -> [StreamItem]
    /// Same lookup, keeping why each failing extension failed.
    func lookUpStreams(type: MediaType, id: String, extensionBaseURLs: [String]) async -> StreamLookup
    /// When each of these titles comes out. A title TMDB cannot answer for is left out, not guessed.
    func fetchReleases(of items: [MediaItem]) async -> [String: TitleReleases]
    /// Same, for one title, so the caller can use the answer as it arrives.
    func fetchReleases(of item: MediaItem) async -> TitleReleases?
    /// Subtitle files the extensions with a `subtitles` resource offer for this file, in extension order.
    func fetchSubtitles(type: MediaType, id: String, stream: StreamItem, extensionBaseURLs: [String]) async -> [AddonSubtitle]
    /// YouTube video id of the title's trailer; opened in the YouTube app, never played in-app.
    func fetchTrailerKey(type: MediaType, id: String) async -> String?
    /// Récupère la fiche détaillée d'un acteur / réalisateur avec sa filmographie.
    func fetchPerson(personID: Int, language: String) async -> PersonDetail?

    // MARK: - Découverte & Catégories enrichies
    func fetchNowPlaying(language: String, region: String) async -> [MediaItem]
    func fetchTrending(type: MediaType, period: String, language: String) async -> [MediaItem]
    func fetchByWatchProvider(type: MediaType, providerID: Int, language: String, region: String, page: Int) async -> DiscoverPage
    func fetchByCompany(companyID: Int, language: String, page: Int) async -> DiscoverPage
    func fetchByNetwork(networkID: Int, language: String, page: Int) async -> DiscoverPage
    func fetchCollection(collectionID: Int, language: String) async -> SagaCollection?
    func fetchCuratedTitles(tmdbIDs: [Int], type: MediaType, language: String) async -> [MediaItem]
    /// Films, series, people and studios for one query (ADR 0046). `correcting`: a misspelt query is searched as the
    /// name it most likely meant, said in `correctedQuery` (ADR 0069); false searches the text exactly as typed.
    func searchAll(query: String, correcting: Bool) async throws -> SearchResults
    /// One page of a search's films or series, for « Voir tout » (ADR 0072). Never throws: a failed page ends the grid.
    func searchPage(type: MediaType, query: String, page: Int) async -> DiscoverPage
    /// One page of a search's people, for « Voir tout » (ADR 0072).
    func searchPeople(query: String, page: Int) async -> (people: [SearchPerson], totalPages: Int)
}

public extension MediaProviding {
    func fetchTrailerKey(type: MediaType, id: String) async -> String? { nil }
    func fetchSubtitles(type: MediaType, id: String, stream: StreamItem, extensionBaseURLs: [String]) async -> [AddonSubtitle] { [] }
    func fetchReleases(of items: [MediaItem]) async -> [String: TitleReleases] { [:] }
    func fetchReleases(of item: MediaItem) async -> TitleReleases? { nil }
    func fetchDetails(type: MediaType, id: String, language: String, tmdbApiKey: String?) async throws -> MediaDetail {
        try await fetchDetails(type: type, id: id)
    }

    func fetchPerson(personID: Int, language: String) async -> PersonDetail? {
        nil
    }

    func fetchNowPlaying(language: String, region: String) async -> [MediaItem] { [] }
    func fetchTrending(type: MediaType, period: String, language: String) async -> [MediaItem] { [] }
    func fetchByWatchProvider(type: MediaType, providerID: Int, language: String, region: String, page: Int) async -> DiscoverPage {
        DiscoverPage(items: [], page: page, totalPages: 1)
    }
    func fetchByCompany(companyID: Int, language: String, page: Int) async -> DiscoverPage {
        DiscoverPage(items: [], page: page, totalPages: 1)
    }
    func fetchByNetwork(networkID: Int, language: String, page: Int) async -> DiscoverPage {
        DiscoverPage(items: [], page: page, totalPages: 1)
    }
    func fetchCollection(collectionID: Int, language: String) async -> SagaCollection? { nil }
    func fetchCuratedTitles(tmdbIDs: [Int], type: MediaType, language: String) async -> [MediaItem] { [] }

    func searchAll(query: String) async throws -> SearchResults {
        try await searchAll(query: query, correcting: true)
    }

    /// The per-type search as one page, for services without paging.
    func searchPage(type: MediaType, query: String, page: Int) async -> DiscoverPage {
        DiscoverPage(items: page == 1 ? ((try? await searchCatalog(type: type, query: query)) ?? []) : [], page: page, totalPages: 1)
    }

    func searchPeople(query: String, page: Int) async -> (people: [SearchPerson], totalPages: Int) { ([], 1) }

    /// Films then series from the per-type search, for services without a combined one.
    func searchAll(query: String, correcting: Bool) async throws -> SearchResults {
        async let movies = searchCatalog(type: .movie, query: query)
        async let series = searchCatalog(type: .series, query: query)
        return SearchResults(titles: try await movies + series)
    }
}

public struct MediaService: MediaProviding {
    private let session: URLSession
    private let tmdbService: TMDBService

    /// The app's own service shares what it just learnt with every other instance (`RecentLookups`); one built on a
    /// given session, as tests do, asks for everything itself.
    private let sharesLookups: Bool

    public init(session: URLSession? = nil) {
        sharesLookups = session == nil
        self.session = session ?? .shared
        self.tmdbService = session.map(TMDBService.init(session:)) ?? TMDBService()
    }

    public func fetchCatalog(type: MediaType, genre: String?) async throws -> [MediaItem] {
        try await tmdbService.fetchPopular(type: type, genre: genre, language: await language(), apiKey: AppPreferences.tmdbApiKey)
    }

    public func searchCatalog(type: MediaType, query: String) async throws -> [MediaItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return try await tmdbService.search(type: type, query: trimmed, language: await language(), apiKey: AppPreferences.tmdbApiKey)
    }

    public func searchAll(query: String, correcting: Bool) async throws -> SearchResults {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return SearchResults() }
        let language = await language()
        let key = AppPreferences.tmdbApiKey
        async let multi = tmdbService.searchMulti(query: term, language: language, apiKey: key)
        // A failed studio search must not hide the titles.
        async let companies = (try? tmdbService.searchCompanies(query: term, language: language, apiKey: key)) ?? []
        let found = try await multi
        // No name resembles the query: it is likely misspelt. Search what it most likely meant, if that finds anything.
        if correcting, found.closestTier > 2, let corrected = await correction(for: term, language: language, key: key) {
            var fixed = try await searchAll(query: corrected, correcting: false)
            if !fixed.isEmpty {
                fixed.correctedQuery = corrected
                return fixed
            }
        }
        let studios = await companies
        // Every studio found: the row shows the first ones, « Voir tout » the rest.
        var results = SearchResults(titles: found.titles, people: found.people, studios: studios)
        if let person = SearchResults.namedPerson(term, people: found.people, firstResultIsPerson: found.firstIsPerson),
           let personID = Int(person.member.id),
           let detail = await fetchPerson(personID: personID, language: language) {
            let lead = switch person.department {
            case "Directing": "Réalisé par"
            case "Writing": "Écrit par"
            default: "Avec"
            }
            // A director's spotlight is what they directed or created, not where they appeared.
            let credits = person.department == "Directing"
                ? detail.credits.filter { ["Réalisation", "Création"].contains($0.character ?? "") }
                : detail.credits
            let works = credits.prefix(30).map { credit in
                MediaItem(id: credit.id, name: credit.title, type: credit.type,
                          poster: credit.posterPath.map { "https://image.tmdb.org/t/p/w500\($0)" },
                          background: credit.backdropPath.map { "https://image.tmdb.org/t/p/w1280\($0)" },
                          releaseInfo: credit.releaseDate.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil })
            }
            // A namesake with nothing to their name is not what the query meant.
            if !works.isEmpty {
                results.spotlight = .init(title: "\(lead) \(person.member.name)", person: person.member, works: Array(works))
            }
        } else if let studio = SearchResults.namedStudio(term, studios: studios, titles: found.titles),
                  case .company(let companyID) = studio.querySource {
            let page = await fetchByCompany(companyID: companyID, language: language, page: 1)
            if !page.items.isEmpty {
                results.spotlight = .init(title: studio.name, studio: studio, works: page.items)
            }
        }
        return results
    }

    /// The name a misspelt query most likely meant: the app's own index of known names, else shorter queries TMDB can
    /// answer (`QueryCorrection.probes`) and the closest name among their answers (a title too recent for the index).
    private func correction(for term: String, language: String, key: String) async -> String? {
        // The names the app carries first (ADR 0070): no request, and the only way to « Hunger » from « hunnger ».
        if let known = SearchIndex.bundled?.correct(term) { return known }
        let probes = QueryCorrection.probes(for: term)
        guard !probes.isEmpty else { return nil }
        let answers = await withTaskGroup(of: (Int, [String]).self) { group in
            for (index, probe) in probes.enumerated() {
                group.addTask { [tmdbService] in
                    let found = try? await tmdbService.searchMulti(query: probe, language: language, apiKey: key)
                    return (index, (found?.titles.map(\.name) ?? []) + (found?.people.map(\.member.name) ?? []))
                }
            }
            var byProbe: [Int: [String]] = [:]
            for await (index, names) in group { byProbe[index] = names }
            // Probe order, so a tie goes to the longest probe's best answer.
            return probes.indices.flatMap { byProbe[$0] ?? [] }
        }
        return QueryCorrection.best(for: term, among: answers)
    }

    public func searchPage(type: MediaType, query: String, page: Int) async -> DiscoverPage {
        let found = try? await tmdbService.searchPage(type: type, query: query, page: page, language: await language(), apiKey: AppPreferences.tmdbApiKey)
        // A failed page ends the grid: `totalPages == page` stops « load more ».
        return found ?? DiscoverPage(items: [], page: page, totalPages: page)
    }

    public func searchPeople(query: String, page: Int) async -> (people: [SearchPerson], totalPages: Int) {
        (try? await tmdbService.searchPeople(query: query, page: page, language: await language(), apiKey: AppPreferences.tmdbApiKey)) ?? ([], page)
    }

    public func fetchDetails(type: MediaType, id: String) async throws -> MediaDetail {
        try await fetchDetails(type: type, id: id, language: await language(), tmdbApiKey: nil)
    }

    public func fetchDetails(type: MediaType, id: String, language: String, tmdbApiKey: String?) async throws -> MediaDetail {
        let override = tmdbApiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return try await tmdbService.fetchTitle(
            id: id, type: type, language: language,
            apiKey: override.isEmpty ? AppPreferences.tmdbApiKey : override
        )
    }

    private func language() async -> String {
        await MainActor.run { AppPreferences.shared.metadataLanguage }
    }

    public func fetchStreams(type: MediaType, id: String, extensionBaseURLs: [String]) async -> [StreamItem] {
        await lookUpStreams(type: type, id: id, extensionBaseURLs: extensionBaseURLs).streams
    }

    /// Extensions know titles by IMDb id: a `tmdb:` id is resolved first.
    private func canonicalID(_ id: String, type: MediaType) async -> String {
        guard id.hasPrefix("tmdb:"), let tmdbInt = Int(id.dropFirst(5)) else { return id }
        // A title's IMDb id never changes: asked once per launch, not before each « Lecture ».
        if sharesLookups, let known = await RecentLookups.shared.imdbID(for: id) { return known }
        let apiKey = await AppPreferences.shared.effectiveTMDBKey
        guard let imdbID = await tmdbService.fetchExternalIMDbID(tmdbID: tmdbInt, type: type, apiKey: apiKey) else { return id }
        if sharesLookups { await RecentLookups.shared.remember(imdbID: imdbID, for: id) }
        return imdbID
    }

    /// The title page asks the extensions whether the title has sources, then « Lecture » asked them all again for
    /// the same answer: the second one takes the first one's, under way or just done.
    public func lookUpStreams(type: MediaType, id: String, extensionBaseURLs: [String]) async -> StreamLookup {
        guard sharesLookups else { return await askExtensions(type: type, id: id, extensionBaseURLs: extensionBaseURLs) }
        let key = "\(type.rawValue)|\(id)|\(extensionBaseURLs.joined(separator: "|"))"
        return await RecentLookups.shared.lookup(key) {
            await askExtensions(type: type, id: id, extensionBaseURLs: extensionBaseURLs)
        }
    }

    private func askExtensions(type: MediaType, id: String, extensionBaseURLs: [String]) async -> StreamLookup {
        let canonicalID = await canonicalID(id, type: type)

        return await withTaskGroup(of: (Int, Result<[StreamItem], Error>).self) { group in
            for (index, base) in extensionBaseURLs.enumerated() {
                group.addTask {
                    // An extension whose manifest says it has no streams for this type or id is not asked.
                    if let manifest = await ManifestCache.shared.manifest(for: base, session: session),
                       !manifest.serves("stream", type: type.rawValue, id: canonicalID) {
                        return (index, .success([]))
                    }
                    do {
                        let response: StreamsResponse = try await get("\(base)/stream/\(type.rawValue)/\(canonicalID).json", timeout: 15)
                        return (index, .success((response.streams ?? []).map { stream in
                            var tagged = stream
                            tagged.extensionURL = base
                            return tagged
                        }))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var byExtension: [(Int, Result<[StreamItem], Error>)] = []
            for await result in group { byExtension.append(result) }
            var lookup = StreamLookup(streams: [])
            // Keep the user's extension order so it acts as a tie-breaker in ranking.
            for (index, result) in byExtension.sorted(by: { $0.0 < $1.0 }) {
                switch result {
                case .success(let streams): lookup.streams += streams
                case .failure(let error):
                    // The host only: the rest of an extension address can carry a provider key.
                    let host = URL(string: extensionBaseURLs[index])?.host ?? "extension"
                    lookup.failures[host] = ExtensionFailure(error)
                }
            }
            return lookup
        }
    }

    public func fetchReleases(of item: MediaItem) async -> TitleReleases? {
        let (apiKey, language) = await MainActor.run { (AppPreferences.shared.effectiveTMDBKey, AppPreferences.shared.metadataLanguage) }
        return await tmdbService.fetchReleases(of: item, region: TMDBService.watchRegion(for: language), language: language, apiKey: apiKey)
    }

    public func fetchReleases(of items: [MediaItem]) async -> [String: TitleReleases] {
        // A few requests at a time: a long library must not open eighty connections at once.
        await withTaskGroup(of: (String, TitleReleases?).self) { group in
            var pending = items.makeIterator()
            var found: [String: TitleReleases] = [:]
            func addNext() -> Bool {
                guard let item = pending.next() else { return false }
                group.addTask { (item.id, await self.fetchReleases(of: item)) }
                return true
            }
            for _ in 0..<6 where addNext() {}
            for await (id, releases) in group {
                if let releases { found[id] = releases }
                _ = addNext()
            }
            return found
        }
    }

    public func fetchSubtitles(type: MediaType, id: String, stream: StreamItem, extensionBaseURLs: [String]) async -> [AddonSubtitle] {
        // Only extensions that declare the resource: asking the others returns 404s.
        let extra = AddonSubtitle.extra(filename: stream.behaviorHints?.filename, videoSize: stream.behaviorHints?.videoSize)
        let id = await canonicalID(id, type: type)
        let path = extra.map { "\(id)/\($0)" } ?? id
        return await withTaskGroup(of: (Int, [AddonSubtitle]).self) { group in
            for (index, base) in extensionBaseURLs.enumerated() {
                group.addTask {
                    guard let manifest = await ManifestCache.shared.manifest(for: base, session: session),
                          manifest.serves("subtitles", type: type.rawValue, id: id) else { return (index, []) }
                    let response: SubtitlesResponse? = try? await get("\(base)/subtitles/\(type.rawValue)/\(path).json", timeout: 8)
                    return (index, response?.subtitles ?? [])
                }
            }
            var byExtension: [(Int, [AddonSubtitle])] = []
            for await result in group { byExtension.append(result) }
            return byExtension.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
    }

    public func fetchTrailerKey(type: MediaType, id: String) async -> String? {
        let (apiKey, language) = await MainActor.run {
            (AppPreferences.shared.effectiveTMDBKey, AppPreferences.shared.metadataLanguage)
        }
        return await tmdbService.fetchYouTubeTrailerKey(id: id, type: type, language: language, apiKey: apiKey)
    }

    public func fetchPerson(personID: Int, language: String) async -> PersonDetail? {
        let apiKey = await AppPreferences.shared.effectiveTMDBKey
        return await tmdbService.fetchPersonDetails(personID: personID, language: language, apiKey: apiKey)
    }

    public func fetchNowPlaying(language: String, region: String = "FR") async -> [MediaItem] {
        let key = await AppPreferences.shared.effectiveTMDBKey
        return await tmdbService.fetchNowPlayingMovies(language: language, region: region, apiKey: key)
    }

    public func fetchTrending(type: MediaType, period: String = "week", language: String) async -> [MediaItem] {
        let key = await AppPreferences.shared.effectiveTMDBKey
        return await tmdbService.fetchTrending(type: type, period: period, language: language, apiKey: key)
    }

    public func fetchByWatchProvider(type: MediaType, providerID: Int, language: String, region: String = "FR", page: Int = 1) async -> DiscoverPage {
        let key = await AppPreferences.shared.effectiveTMDBKey
        return await tmdbService.fetchByWatchProvider(type: type, providerID: providerID, language: language, region: region, page: page, apiKey: key)
    }

    public func fetchByCompany(companyID: Int, language: String, page: Int = 1) async -> DiscoverPage {
        let key = await AppPreferences.shared.effectiveTMDBKey
        return await tmdbService.fetchByCompany(companyID: companyID, language: language, page: page, apiKey: key)
    }

    public func fetchByNetwork(networkID: Int, language: String, page: Int = 1) async -> DiscoverPage {
        let key = await AppPreferences.shared.effectiveTMDBKey
        return await tmdbService.fetchByNetwork(networkID: networkID, language: language, page: page, apiKey: key)
    }

    public func fetchCollection(collectionID: Int, language: String) async -> SagaCollection? {
        let key = await AppPreferences.shared.effectiveTMDBKey
        return await tmdbService.fetchCollection(collectionID: collectionID, language: language, apiKey: key)
    }

    public func fetchCuratedTitles(tmdbIDs: [Int], type: MediaType, language: String) async -> [MediaItem] {
        let key = await AppPreferences.shared.effectiveTMDBKey
        return await tmdbService.fetchCuratedTitles(tmdbIDs: tmdbIDs, type: type, language: language, apiKey: key)
    }

    private func get<T: Decodable>(_ endpoint: String, timeout: TimeInterval = 20) async throws -> T {
        guard let url = URL(string: endpoint) else { throw MediaServiceError.invalidURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw MediaServiceError.badStatus(http.statusCode)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// What one part of the app just asked and another is about to ask again.
actor RecentLookups {
    static let shared = RecentLookups()

    private var imdbIDs: [String: String] = [:]
    private var lookups: [String: (task: Task<StreamLookup, Never>, at: Date)] = [:]
    /// A lookup older than this is asked again: an extension's links and its list of sources both change.
    static let lifetime: TimeInterval = 90

    func imdbID(for id: String) -> String? { imdbIDs[id] }
    func remember(imdbID: String, for id: String) { imdbIDs[id] = imdbID }

    /// The answer to the same lookup asked less than `lifetime` ago, once: the next one asks the extensions again,
    /// so « Réessayer » never gets the answer that just failed.
    func lookup(_ key: String, now: Date = Date(), _ ask: @escaping @Sendable () async -> StreamLookup) async -> StreamLookup {
        if let recent = lookups.removeValue(forKey: key), now.timeIntervalSince(recent.at) < Self.lifetime {
            return await recent.task.value
        }
        let task = Task { await ask() }
        lookups[key] = (task, now)
        let answer = await task.value
        // An answer without a source is not kept: an extension that failed is asked again at once.
        if answer.streams.isEmpty, lookups[key]?.task == task { lookups[key] = nil }
        return answer
    }
}
