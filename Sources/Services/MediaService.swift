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
public protocol MediaProviding: Sendable {
    func fetchCatalog(type: MediaType, genre: String?) async throws -> [MediaItem]
    func searchCatalog(type: MediaType, query: String) async throws -> [MediaItem]
    func fetchDetails(type: MediaType, id: String) async throws -> MediaDetail
    func fetchDetails(type: MediaType, id: String, language: String, tmdbApiKey: String?) async throws -> MediaDetail
    /// Queries every extension in parallel; a failing extension is skipped, not fatal.
    func fetchStreams(type: MediaType, id: String, extensionBaseURLs: [String]) async -> [StreamItem]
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
    /// Films, series, people and studios for one query (ADR 0046).
    func searchAll(query: String) async throws -> SearchResults
}

public extension MediaProviding {
    func fetchTrailerKey(type: MediaType, id: String) async -> String? { nil }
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

    /// Films then series from the per-type search, for services without a combined one.
    func searchAll(query: String) async throws -> SearchResults {
        async let movies = searchCatalog(type: .movie, query: query)
        async let series = searchCatalog(type: .series, query: query)
        return SearchResults(titles: try await movies + series)
    }
}

public struct MediaService: MediaProviding {
    private let session: URLSession
    private let tmdbService: TMDBService

    public init(session: URLSession? = nil) {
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

    public func searchAll(query: String) async throws -> SearchResults {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return SearchResults() }
        let language = await language()
        let key = AppPreferences.tmdbApiKey
        async let multi = tmdbService.searchMulti(query: term, language: language, apiKey: key)
        // A failed studio search must not hide the titles.
        async let companies = (try? tmdbService.searchCompanies(query: term, language: language, apiKey: key)) ?? []
        let found = try await multi
        let studios = await companies
        var results = SearchResults(titles: found.titles, people: found.people, studios: Array(studios.prefix(10)))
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
        var canonicalID = id
        if id.hasPrefix("tmdb:") {
            let tmdbRaw = String(id.dropFirst(5))
            let apiKey = await AppPreferences.shared.effectiveTMDBKey
            if let tmdbInt = Int(tmdbRaw),
               let resolved = await tmdbService.fetchExternalIMDbID(tmdbID: tmdbInt, type: type, apiKey: apiKey) {
                canonicalID = resolved
            }
        }

        let fromExtensions: [StreamItem] = await withTaskGroup(of: (Int, [StreamItem]).self) { group in
            for (index, base) in extensionBaseURLs.enumerated() {
                group.addTask {
                    let response: StreamsResponse? = try? await get("\(base)/stream/\(type.rawValue)/\(canonicalID).json", timeout: 15)
                    let streams = (response?.streams ?? []).map { stream in
                        var tagged = stream
                        tagged.extensionURL = base
                        return tagged
                    }
                    return (index, streams)
                }
            }
            var byExtension: [(Int, [StreamItem])] = []
            for await result in group { byExtension.append(result) }
            // Keep the user's extension order so it acts as a tie-breaker in ranking.
            return byExtension.sorted { $0.0 < $1.0 }.flatMap(\.1)
        }
        return fromExtensions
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
