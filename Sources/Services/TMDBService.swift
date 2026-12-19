import Foundation

/// Modèles de décodage JSON pour l'API TMDB v3
struct TMDBFindResponse: Decodable {
    let movie_results: [TMDBFindMovieResult]?
    let tv_results: [TMDBFindTVResult]?
}

struct TMDBFindMovieResult: Decodable {
    let id: Int
}

struct TMDBFindTVResult: Decodable {
    let id: Int
}

private struct TMDBPageResponse<T: Decodable>: Decodable {
    let page: Int?
    let total_pages: Int?
    let results: [T]
}

private struct TMDBMovieItem: Decodable {
    let id: Int
    let title: String?
    let original_title: String?
    let overview: String?
    let poster_path: String?
    let backdrop_path: String?
    let release_date: String?
    let vote_average: Double?

    func toMediaItem() -> MediaItem {
        let displayTitle = (title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? title : original_title) ?? "Film"
        let year = release_date.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let poster = poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" }
        let background = backdrop_path.map { "https://image.tmdb.org/t/p/w1280\($0)" }
        let rating = vote_average.map { String(format: "%.1f", $0) }
        return MediaItem(
            id: "tmdb:\(id)",
            name: displayTitle,
            type: .movie,
            poster: poster,
            background: background,
            description: overview?.trimmingCharacters(in: .whitespacesAndNewlines),
            releaseInfo: year,
            imdbRating: rating
        )
    }
}

/// One result of `search/multi`: a film, a series or a person.
private struct TMDBMultiItem: Decodable {
    let id: Int
    let media_type: String?
    let title: String?
    let original_title: String?
    let name: String?
    let original_name: String?
    let overview: String?
    let poster_path: String?
    let backdrop_path: String?
    let release_date: String?
    let first_air_date: String?
    let vote_average: Double?
    let profile_path: String?
    let known_for_department: String?
    let popularity: Double?
}

private struct TMDBCompanyItem: Decodable {
    let id: Int
    let name: String
    let logo_path: String?
}

private struct TMDBTVItem: Decodable {
    let id: Int
    let name: String?
    let original_name: String?
    let overview: String?
    let poster_path: String?
    let backdrop_path: String?
    let first_air_date: String?
    let vote_average: Double?

    func toMediaItem() -> MediaItem {
        let displayTitle = (name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? name : original_name) ?? "Série"
        let year = first_air_date.flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil }
        let poster = poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" }
        let background = backdrop_path.map { "https://image.tmdb.org/t/p/w1280\($0)" }
        let rating = vote_average.map { String(format: "%.1f", $0) }
        return MediaItem(
            id: "tmdb:\(id)",
            name: displayTitle,
            type: .series,
            poster: poster,
            background: background,
            description: overview?.trimmingCharacters(in: .whitespacesAndNewlines),
            releaseInfo: year,
            imdbRating: rating
        )
    }
}

private struct TMDBCollectionResponse: Decodable {
    let id: Int
    let name: String
    let overview: String?
    let poster_path: String?
    let backdrop_path: String?
    let parts: [TMDBMovieItem]?
}

private struct TMDBMovieDetail: Decodable {
    let id: Int
    let title: String?
    let overview: String?
    let genres: [TMDBGenre]?
    let credits: TMDBCredits?
}

private struct TMDBTVDetail: Decodable {
    let id: Int
    let name: String?
    let overview: String?
    let genres: [TMDBGenre]?
    let credits: TMDBCredits?
}

private struct TMDBGenre: Decodable {
    let id: Int
    let name: String
}

private struct TMDBCredits: Decodable {
    let cast: [TMDBCastItem]?
    let crew: [TMDBCrewItem]?
}

private struct TMDBCastItem: Decodable {
    let id: Int
    let name: String
    let character: String?
    let profile_path: String?
    let order: Int?
}

private struct TMDBCrewItem: Decodable {
    let id: Int
    let name: String
    let job: String?
    let profile_path: String?
}

/// A recommended title: movies carry `title`/`release_date`, series `name`/`first_air_date`.
private struct TMDBRecommendation: Decodable {
    let id: Int
    let title: String?
    let name: String?
    let original_title: String?
    let original_name: String?
    let overview: String?
    let poster_path: String?
    let backdrop_path: String?
    let release_date: String?
    let first_air_date: String?
    let vote_average: Double?

    func toMediaItem(type: MediaType) -> MediaItem {
        switch type {
        case .movie:
            TMDBMovieItem(id: id, title: title, original_title: original_title, overview: overview, poster_path: poster_path,
                          backdrop_path: backdrop_path, release_date: release_date, vote_average: vote_average).toMediaItem()
        case .series:
            TMDBTVItem(id: id, name: name, original_name: original_name, overview: overview, poster_path: poster_path,
                       backdrop_path: backdrop_path, first_air_date: first_air_date, vote_average: vote_average).toMediaItem()
        }
    }
}

private struct TMDBSeasonDetail: Decodable {
    let season_number: Int
    let episodes: [TMDBEpisodeItem]?
}

private struct TMDBEpisodeItem: Decodable {
    let episode_number: Int
    let name: String?
    let overview: String?
    let still_path: String?
    let air_date: String?
}

private struct TMDBPersonResponse: Decodable {
    let id: Int
    let name: String
    let biography: String?
    let profile_path: String?
    let birthday: String?
    let place_of_birth: String?
    let known_for_department: String?
    let combined_credits: TMDBPersonCombinedCredits?
}

private struct TMDBPersonCombinedCredits: Decodable {
    let cast: [TMDBPersonCreditItem]?
    let crew: [TMDBPersonCreditItem]?
}

private struct TMDBPersonCreditItem: Decodable {
    let id: Int
    let title: String?
    let name: String?
    let media_type: String?
    let character: String?
    let job: String?
    let release_date: String?
    let first_air_date: String?
    let poster_path: String?
    let backdrop_path: String?
    let vote_average: Double?
    let vote_count: Int?
    let popularity: Double?
    let overview: String?
    /// Series only: how many episodes the person is in.
    let episode_count: Int?
}

private struct TMDBExternalIDsResponse: Decodable {
    let imdb_id: String?
}

private struct TMDBVideosResponse: Decodable {
    let results: [TMDBVideoItem]?
}

public struct TMDBVideoItem: Decodable, Equatable, Sendable {
    public let key: String?
    public let name: String?
    public let site: String?
    public let type: String?
    public let official: Bool?
    public let iso_639_1: String?

    public init(
        key: String?,
        name: String? = nil,
        site: String? = "YouTube",
        type: String?,
        official: Bool? = nil,
        iso_639_1: String?
    ) {
        self.key = key
        self.name = name
        self.site = site
        self.type = type
        self.official = official
        self.iso_639_1 = iso_639_1
    }
}

/// Résultat enrichi et traduit issu de TMDB
public struct TMDBEnrichedMeta: Sendable {
    public let tmdbID: Int
    public let localizedTitle: String?
    public let localizedOverview: String?
    public let localizedGenres: [String]?
    public let directors: [String]?
    public let castMembers: [CastMember]
    public let watchProviders: [WatchProvider]
}

/// Service de communication avec The Movie Database (TMDB v3) pour la localisation et le casting enrichi.
public struct TMDBService: Sendable {
    private let baseURL = "https://api.themoviedb.org/3"
    private let session: URLSession

    public init(session: URLSession = TMDBService.patientSession) {
        self.session = session
    }

    /// Waits for a network path instead of failing at once: right after an install or a wake-up the first
    /// requests can leave before the connection is usable, and the home then showed an error for good.
    public static let patientSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForRequest = 15
        // How long a request may wait for connectivity before the error screen shows.
        configuration.timeoutIntervalForResource = 20
        return URLSession(configuration: configuration)
    }()

    /// TMDB answered with something else than 200 (429 when rate limited, 5xx when it is down).
    public struct HTTPError: LocalizedError, Equatable {
        public let status: Int
        public var errorDescription: String? { "Le catalogue ne répond pas pour le moment (code \(status))." }
    }

    /// TMDB's alternate API host: some networks block or fail to reach `api.themoviedb.org`.
    static let fallbackHost = "api.tmdb.org"

    /// The same request on TMDB's alternate host, for a URL on the main one.
    static func fallbackURL(for url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.host == "api.themoviedb.org" else { return nil }
        components.host = fallbackHost
        return components.url
    }

    /// How long an answer TMDB gave is used again without asking. TMDB lets most answers be kept for minutes or hours,
    /// but sends some home lists with `max-age=0`: each page then waited for a round trip per such list although
    /// nothing had changed (three lists of the series tab, about 100 ms each time; scripts/perf).
    static let answerFreshness: TimeInterval = 600

    private static let httpDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter
    }()

    /// The cached answer to this request when TMDB sent it less than `answerFreshness` ago.
    private func recentAnswer(for url: URL, now: Date = Date()) -> (Data, URLResponse)? {
        guard let cached = session.configuration.urlCache?.cachedResponse(for: URLRequest(url: url)),
              let response = cached.response as? HTTPURLResponse, response.statusCode == 200,
              let sent = response.value(forHTTPHeaderField: "Date").flatMap(Self.httpDate.date(from:)),
              now.timeIntervalSince(sent) < Self.answerFreshness, now.timeIntervalSince(sent) > -60 else { return nil }
        return (cached.data, response)
    }

    /// A request that fails to reach TMDB (no answer, not an HTTP error) is sent once more through the alternate host.
    private func request(_ url: URL) async throws -> (Data, URLResponse) {
        if let recent = recentAnswer(for: url) { return recent }
        do {
            return try await session.data(from: url)
        } catch let error as URLError where error.code != .cancelled {
            guard let fallback = Self.fallbackURL(for: url) else { throw error }
            return try await session.data(from: fallback)
        }
    }

    /// Convertit un code de langue court (ex: "fr") en code BCP-47 attendu par TMDB ("fr-FR").
    public static func tmdbLanguageCode(_ code: String) -> String {
        switch code.lowercased() {
        case "fr": return "fr-FR"
        case "en": return "en-US"
        case "es": return "es-ES"
        case "de": return "de-DE"
        case "it": return "it-IT"
        case "pt": return "pt-BR"
        case "ja": return "ja-JP"
        default:
            return code.contains("-") ? code : "\(code)-\(code.uppercased())"
        }
    }

    /// Région JustWatch alignée sur la langue métadonnées (hubs catalogue = FR).
    public static func watchRegion(for language: String) -> String {
        switch String(language.prefix(2)).lowercased() {
        case "en": return "US"
        case "fr": return "FR"
        case "es": return "ES"
        case "de": return "DE"
        case "it": return "IT"
        case "pt": return "BR"
        case "ja": return "JP"
        default: return "FR"
        }
    }

    /// Récupère les métadonnées traduites et le casting complet à partir d'un identifiant IMDb (`tt...`).
    public func fetchEnrichedMeta(imdbID: String, type: MediaType, language: String, apiKey: String) async -> TMDBEnrichedMeta? {
        guard imdbID.hasPrefix("tt"), !apiKey.isEmpty else { return nil }
        let lang = Self.tmdbLanguageCode(language)

        // 1. Trouver le média sur TMDB via son identifiant IMDb
        let findEndpoint = "\(baseURL)/find/\(imdbID)?api_key=\(apiKey)&external_source=imdb_id&language=\(lang)"
        guard let findURL = URL(string: findEndpoint),
              let (findData, findResp) = try? await request(findURL),
              (findResp as? HTTPURLResponse)?.statusCode == 200,
              let findResult = try? JSONDecoder().decode(TMDBFindResponse.self, from: findData) else {
            return nil
        }

        let region = Self.watchRegion(for: language)
        switch type {
        case .movie:
            guard let movieItem = findResult.movie_results?.first else { return nil }
            return await fetchMovieDetail(tmdbID: movieItem.id, language: lang, region: region, apiKey: apiKey)
        case .series:
            guard let tvItem = findResult.tv_results?.first else { return nil }
            return await fetchTVDetail(tmdbID: tvItem.id, language: lang, region: region, apiKey: apiKey)
        }
    }

    /// Flatrate puis rent/buy, dédoublonnés, pour la région JustWatch.
    public static func pickWatchProviders(from regionPayload: [String: Any]?, limit: Int = 8) -> [WatchProvider] {
        guard let regionPayload else { return [] }
        var seen = Set<Int>()
        var result: [WatchProvider] = []
        for key in ["flatrate", "free", "ads", "rent", "buy"] {
            let rows = regionPayload[key] as? [[String: Any]] ?? []
            for row in rows {
                guard let id = row["provider_id"] as? Int,
                      let name = row["provider_name"] as? String,
                      seen.insert(id).inserted else { continue }
                result.append(WatchProvider(id: id, name: name, logoPath: row["logo_path"] as? String))
                if result.count >= limit { return result }
            }
        }
        return result
    }

    public func fetchWatchProviders(tmdbID: Int, type: MediaType, region: String, apiKey: String) async -> [WatchProvider] {
        guard !apiKey.isEmpty else { return [] }
        let path = type == .movie ? "movie" : "tv"
        let endpoint = "\(baseURL)/\(path)/\(tmdbID)/watch/providers?api_key=\(apiKey)"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = payload["results"] as? [String: Any] else {
            return []
        }
        let regionPayload = results[region] as? [String: Any]
            ?? results["FR"] as? [String: Any]
            ?? results["US"] as? [String: Any]
        return Self.pickWatchProviders(from: regionPayload)
    }

    /// Clé YouTube de la bande-annonce (Trailer > Teaser), via IMDb ou id `tmdb:`.
    /// Prefers videos in `language` (metadata preference), then English, then any.
    public func fetchYouTubeTrailerKey(id: String, type: MediaType, language: String, apiKey: String) async -> String? {
        guard !apiKey.isEmpty else { return nil }
        let tmdbID: Int
        if id.hasPrefix("tmdb:"), let raw = Int(id.dropFirst(5)) {
            tmdbID = raw
        } else if id.hasPrefix("tt") {
            let findEndpoint = "\(baseURL)/find/\(id)?api_key=\(apiKey)&external_source=imdb_id"
            guard let findURL = URL(string: findEndpoint),
                  let (findData, findResp) = try? await request(findURL),
                  (findResp as? HTTPURLResponse)?.statusCode == 200,
                  let findResult = try? JSONDecoder().decode(TMDBFindResponse.self, from: findData) else {
                return nil
            }
            switch type {
            case .movie:
                guard let movie = findResult.movie_results?.first else { return nil }
                tmdbID = movie.id
            case .series:
                guard let show = findResult.tv_results?.first else { return nil }
                tmdbID = show.id
            }
        } else {
            return nil
        }

        let lang = Self.tmdbLanguageCode(language)
        let short = String(lang.prefix(2)).lowercased()
        var includeLangs = [short]
        if short != "en" { includeLangs.append("en") }
        includeLangs.append("null")
        let path = type == .movie ? "movie" : "tv"
        let endpoint =
            "\(baseURL)/\(path)/\(tmdbID)/videos?api_key=\(apiKey)&language=\(lang)&include_video_language=\(includeLangs.joined(separator: ","))"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let payload = try? JSONDecoder().decode(TMDBVideosResponse.self, from: data),
              let results = payload.results else {
            return nil
        }

        let youtube = results.filter { ($0.site ?? "").caseInsensitiveCompare("YouTube") == .orderedSame }
        guard let key = Self.pickTrailerKey(from: youtube, preferredLanguage: short) else { return nil }
        return key
    }

    /// Trailer/Teaser in preferred language first, then English, then any.
    /// Prefers official uploads and demotes auto-dub / AI labels in the TMDB name.
    public static func pickTrailerKey(from videos: [TMDBVideoItem], preferredLanguage: String) -> String? {
        let preferred = preferredLanguage.lowercased()
        let ranked = videos.sorted { lhs, rhs in
            trailerRank(lhs, preferred: preferred) > trailerRank(rhs, preferred: preferred)
        }
        let key = ranked.first?.key?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (key?.isEmpty == false) ? key : nil
    }

    static func trailerRank(_ video: TMDBVideoItem, preferred: String) -> Int {
        let type = (video.type ?? "").lowercased()
        let lang = (video.iso_639_1 ?? "").lowercased()
        let name = (video.name ?? "").lowercased()
        var score = 0
        switch type {
        case "trailer": score += 300
        case "teaser": score += 200
        default: score += 50
        }
        if lang == preferred { score += 200 }
        else if lang == "en" && preferred != "en" { score += 80 }
        else if lang.isEmpty { score += 40 }
        if video.official == true { score += 40 }
        if preferred == "fr", name.contains("vf") || name.contains("français") || name.contains("french") {
            score += 30
        }
        // YouTube auto-dub uploads often land in TMDB with a localized iso code — skip when named as such.
        if name.contains("auto") && (name.contains("dub") || name.contains("doubl")) { score -= 400 }
        if name.contains("ai dub") || name.contains("machine") { score -= 400 }
        return score
    }

    /// Récupère la liste des épisodes traduits pour une saison donnée.
    public func fetchSeasonEpisodes(tmdbID: Int, season: Int, language: String, apiKey: String) async -> [Int: (name: String?, overview: String?)] {
        guard !apiKey.isEmpty else { return [:] }
        let lang = Self.tmdbLanguageCode(language)
        let endpoint = "\(baseURL)/tv/\(tmdbID)/season/\(season)?api_key=\(apiKey)&language=\(lang)"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let seasonDetail = try? JSONDecoder().decode(TMDBSeasonDetail.self, from: data),
              let episodes = seasonDetail.episodes else {
            return [:]
        }

        var map: [Int: (name: String?, overview: String?)] = [:]
        for ep in episodes {
            map[ep.episode_number] = (ep.name, ep.overview)
        }
        return map
    }

    /// Récupère la fiche détaillée d'une personne avec sa filmographie (films et séries dédoublonnés et triés).
    public func fetchPersonDetails(personID: Int, language: String, apiKey: String) async -> PersonDetail? {
        guard !apiKey.isEmpty else { return nil }
        let lang = Self.tmdbLanguageCode(language)
        let endpoint = "\(baseURL)/person/\(personID)?api_key=\(apiKey)&append_to_response=combined_credits&language=\(lang)"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let person = try? JSONDecoder().decode(TMDBPersonResponse.self, from: data) else {
            return nil
        }

        // Talk shows and award ceremonies list a guest as « Self »: not part of anyone's work.
        // A series counts when the person is in more than a couple of episodes: one-episode guest roles are cameos.
        let acted = (person.combined_credits?.cast ?? []).filter {
            !Self.isSelfAppearance($0.character) && ($0.media_type != "tv" || ($0.episode_count ?? 0) > Self.guestEpisodeLimit)
        }
        let directed = (person.combined_credits?.crew ?? []).filter { Self.directorLabel(job: $0.job) != nil }
        // A title someone both directed and played in is listed once, under their main trade.
        let rawCredits = person.known_for_department == "Directing" ? directed + acted : acted + directed
        var seenIDs = Set<Int>()
        var credits: [PersonCredit] = []

        for item in rawCredits {
            guard !seenIDs.contains(item.id) else { continue }
            seenIDs.insert(item.id)

            let isTV = item.media_type == "tv"
            let type: MediaType = isTV ? .series : .movie
            let displayTitle = (isTV ? item.name : item.title)?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let title = displayTitle, !title.isEmpty else { continue }

            let releaseDate = isTV ? item.first_air_date : item.release_date
            let cleanChar = (item.character ?? Self.directorLabel(job: item.job))?.trimmingCharacters(in: .whitespacesAndNewlines)

            credits.append(
                PersonCredit(
                    id: "tmdb:\(item.id)",
                    tmdbID: item.id,
                    title: title,
                    type: type,
                    character: cleanChar?.isEmpty == false ? cleanChar : nil,
                    releaseDate: releaseDate,
                    posterPath: item.poster_path,
                    backdropPath: item.backdrop_path,
                    voteAverage: item.vote_average,
                    popularity: item.popularity
                )
            )
        }

        credits.sort { ($0.popularity ?? 0) > ($1.popularity ?? 0) }

        return PersonDetail(
            id: "\(person.id)",
            name: person.name,
            biography: person.biography?.trimmingCharacters(in: .whitespacesAndNewlines),
            profilePath: person.profile_path,
            birthday: person.birthday,
            placeOfBirth: person.place_of_birth,
            credits: credits
        )
    }

    /// Résout l'identifiant IMDb (`tt...`) à partir d'un identifiant TMDB numérique.
    public func fetchExternalIMDbID(tmdbID: Int, type: MediaType, apiKey: String) async -> String? {
        guard !apiKey.isEmpty else { return nil }
        let typePath = (type == .series) ? "tv" : "movie"
        let endpoint = "\(baseURL)/\(typePath)/\(tmdbID)/external_ids?api_key=\(apiKey)"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let result = try? JSONDecoder().decode(TMDBExternalIDsResponse.self, from: data) else {
            return nil
        }
        return result.imdb_id?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Découverte & Catégories

    /// Films actuellement à l'affiche au cinéma (région France par défaut)
    public func fetchNowPlayingMovies(language: String, region: String = "FR", apiKey: String) async -> [MediaItem] {
        guard !apiKey.isEmpty else { return [] }
        let lang = Self.tmdbLanguageCode(language)
        let endpoint = "\(baseURL)/movie/now_playing?api_key=\(apiKey)&language=\(lang)&region=\(region)&page=1"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let page = try? JSONDecoder().decode(TMDBPageResponse<TMDBMovieItem>.self, from: data) else {
            return []
        }
        return page.results.map { $0.toMediaItem() }
    }

    /// Tendances de la semaine ou du jour pour films ou séries
    public func fetchTrending(type: MediaType, period: String = "week", language: String, apiKey: String) async -> [MediaItem] {
        guard !apiKey.isEmpty else { return [] }
        let lang = Self.tmdbLanguageCode(language)
        let typePath = (type == .series) ? "tv" : "movie"
        let endpoint = "\(baseURL)/trending/\(typePath)/\(period)?api_key=\(apiKey)&language=\(lang)&page=1"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else {
            return []
        }

        switch type {
        case .movie:
            let page = try? JSONDecoder().decode(TMDBPageResponse<TMDBMovieItem>.self, from: data)
            return page?.results.map { $0.toMediaItem() } ?? []
        case .series:
            let page = try? JSONDecoder().decode(TMDBPageResponse<TMDBTVItem>.self, from: data)
            return page?.results.map { $0.toMediaItem() } ?? []
        }
    }

    /// One discover page for a watch provider. Hub UI appends pages as the user scrolls.
    public func fetchByWatchProvider(
        type: MediaType,
        providerID: Int,
        language: String,
        region: String = "FR",
        page: Int = 1,
        apiKey: String
    ) async -> DiscoverPage {
        guard !apiKey.isEmpty else { return DiscoverPage(items: [], page: page, totalPages: 1) }
        let lang = Self.tmdbLanguageCode(language)
        let typePath = (type == .series) ? "tv" : "movie"
        let endpoint = "\(baseURL)/discover/\(typePath)?api_key=\(apiKey)&language=\(lang)&watch_region=\(region)&with_watch_providers=\(providerID)&sort_by=popularity.desc&page=\(page)"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200 else {
            return DiscoverPage(items: [], page: page, totalPages: page)
        }
        switch type {
        case .movie:
            let decoded = try? JSONDecoder().decode(TMDBPageResponse<TMDBMovieItem>.self, from: data)
            return DiscoverPage(
                items: decoded?.results.map { $0.toMediaItem() } ?? [],
                page: page,
                totalPages: decoded?.total_pages ?? page
            )
        case .series:
            let decoded = try? JSONDecoder().decode(TMDBPageResponse<TMDBTVItem>.self, from: data)
            return DiscoverPage(
                items: decoded?.results.map { $0.toMediaItem() } ?? [],
                page: page,
                totalPages: decoded?.total_pages ?? page
            )
        }
    }

    /// One discover page for a production company.
    public func fetchByCompany(companyID: Int, language: String, page: Int = 1, apiKey: String) async -> DiscoverPage {
        guard !apiKey.isEmpty else { return DiscoverPage(items: [], page: page, totalPages: 1) }
        let lang = Self.tmdbLanguageCode(language)
        let endpoint = "\(baseURL)/discover/movie?api_key=\(apiKey)&language=\(lang)&with_companies=\(companyID)&sort_by=popularity.desc&page=\(page)"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(TMDBPageResponse<TMDBMovieItem>.self, from: data) else {
            return DiscoverPage(items: [], page: page, totalPages: page)
        }
        return DiscoverPage(
            items: decoded.results.map { $0.toMediaItem() },
            page: page,
            totalPages: decoded.total_pages ?? page
        )
    }

    /// One discover page for a TV network.
    public func fetchByNetwork(networkID: Int, language: String, page: Int = 1, apiKey: String) async -> DiscoverPage {
        guard !apiKey.isEmpty else { return DiscoverPage(items: [], page: page, totalPages: 1) }
        let lang = Self.tmdbLanguageCode(language)
        let endpoint = "\(baseURL)/discover/tv?api_key=\(apiKey)&language=\(lang)&with_networks=\(networkID)&sort_by=popularity.desc&page=\(page)"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(TMDBPageResponse<TMDBTVItem>.self, from: data) else {
            return DiscoverPage(items: [], page: page, totalPages: page)
        }
        return DiscoverPage(
            items: decoded.results.map { $0.toMediaItem() },
            page: page,
            totalPages: decoded.total_pages ?? page
        )
    }

    /// Détail complet d'une saga / collection avec tous ses volets ordonnés
    public func fetchCollection(collectionID: Int, language: String, apiKey: String) async -> SagaCollection? {
        guard !apiKey.isEmpty else { return nil }
        let lang = Self.tmdbLanguageCode(language)
        let endpoint = "\(baseURL)/collection/\(collectionID)?api_key=\(apiKey)&language=\(lang)"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let collection = try? JSONDecoder().decode(TMDBCollectionResponse.self, from: data) else {
            return nil
        }

        let rawParts = collection.parts ?? []
        // Announced films have no date yet: they go last, not first.
        let undated = "9999"
        let sortedParts = rawParts.sorted {
            ($0.release_date.flatMap { $0.isEmpty ? nil : $0 } ?? undated) < ($1.release_date.flatMap { $0.isEmpty ? nil : $0 } ?? undated)
        }
        let items = sortedParts.map { $0.toMediaItem() }

        return SagaCollection(
            id: "collection:\(collection.id)",
            tmdbCollectionID: collection.id,
            name: collection.name,
            overview: collection.overview,
            posterPath: collection.poster_path,
            backdropPath: collection.backdrop_path,
            partsCount: items.count,
            parts: items
        )
    }

    /// Récupère en parallèle une sélection de titres par leurs identifiants TMDB (ex: palmarès de festivals)
    public func fetchCuratedTitles(tmdbIDs: [Int], type: MediaType, language: String, apiKey: String) async -> [MediaItem] {
        guard !apiKey.isEmpty, !tmdbIDs.isEmpty else { return [] }
        let lang = Self.tmdbLanguageCode(language)
        let typePath = (type == .series) ? "tv" : "movie"

        return await withTaskGroup(of: (Int, MediaItem?).self) { group in
            for (index, id) in tmdbIDs.enumerated() {
                group.addTask {
                    let endpoint = "\(self.baseURL)/\(typePath)/\(id)?api_key=\(apiKey)&language=\(lang)"
                    guard let url = URL(string: endpoint),
                          let (data, resp) = try? await self.request(url),
                          (resp as? HTTPURLResponse)?.statusCode == 200 else {
                        return (index, nil)
                    }

                    switch type {
                    case .movie:
                        let movie = try? JSONDecoder().decode(TMDBMovieItem.self, from: data)
                        return (index, movie?.toMediaItem())
                    case .series:
                        let tv = try? JSONDecoder().decode(TMDBTVItem.self, from: data)
                        return (index, tv?.toMediaItem())
                    }
                }
            }

            var results = [(Int, MediaItem)](repeating: (0, MediaItem(id: "", name: "", type: type)), count: tmdbIDs.count)
            var collected = [Int: MediaItem]()
            for await (index, item) in group {
                if let item { collected[index] = item }
            }
            return tmdbIDs.indices.compactMap { collected[$0] }
        }
    }

    // MARK: - Privé

    private func fetchMovieDetail(tmdbID: Int, language: String, region: String, apiKey: String) async -> TMDBEnrichedMeta? {
        let endpoint = "\(baseURL)/movie/\(tmdbID)?api_key=\(apiKey)&language=\(language)&append_to_response=credits"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let detail = try? JSONDecoder().decode(TMDBMovieDetail.self, from: data) else {
            return nil
        }

        let directors = detail.credits?.crew?
            .filter { $0.job?.lowercased() == "director" }
            .map(\.name)

        let castMembers = Self.castMembers(from: detail.credits)

        let cleanTitle = detail.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanOverview = detail.overview?.trimmingCharacters(in: .whitespacesAndNewlines)
        let providersEnabled = await MainActor.run { AppPreferences.shared.showWatchProviders }
        let providers = providersEnabled
            ? await fetchWatchProviders(tmdbID: tmdbID, type: .movie, region: region, apiKey: apiKey)
            : []

        return TMDBEnrichedMeta(
            tmdbID: tmdbID,
            localizedTitle: cleanTitle?.isEmpty == false ? cleanTitle : nil,
            localizedOverview: cleanOverview?.isEmpty == false ? cleanOverview : nil,
            localizedGenres: detail.genres?.map(\.name),
            directors: directors?.isEmpty == false ? directors : nil,
            castMembers: castMembers,
            watchProviders: providers
        )
    }

    private func fetchTVDetail(tmdbID: Int, language: String, region: String, apiKey: String) async -> TMDBEnrichedMeta? {
        let endpoint = "\(baseURL)/tv/\(tmdbID)?api_key=\(apiKey)&language=\(language)&append_to_response=credits"
        guard let url = URL(string: endpoint),
              let (data, resp) = try? await request(url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let detail = try? JSONDecoder().decode(TMDBTVDetail.self, from: data) else {
            return nil
        }

        let directors = detail.credits?.crew?
            .filter { ["director", "creator", "series director"].contains($0.job?.lowercased()) }
            .map(\.name)

        let castMembers = Self.castMembers(from: detail.credits)

        let cleanTitle = detail.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanOverview = detail.overview?.trimmingCharacters(in: .whitespacesAndNewlines)
        let providersEnabled = await MainActor.run { AppPreferences.shared.showWatchProviders }
        let providers = providersEnabled
            ? await fetchWatchProviders(tmdbID: tmdbID, type: .series, region: region, apiKey: apiKey)
            : []

        return TMDBEnrichedMeta(
            tmdbID: tmdbID,
            localizedTitle: cleanTitle?.isEmpty == false ? cleanTitle : nil,
            localizedOverview: cleanOverview?.isEmpty == false ? cleanOverview : nil,
            localizedGenres: detail.genres?.map(\.name),
            directors: directors?.isEmpty == false ? directors : nil,
            castMembers: castMembers,
            watchProviders: providers
        )
    }
}

// MARK: - Own catalog (ADR 0026)
// Home rows, search and title pages come from TMDB; extensions are only asked for streams.

private struct TMDBTitleDetail: Decodable {
    struct ExternalIDs: Decodable { let imdb_id: String? }
    struct Logo: Decodable { let file_path: String; let iso_639_1: String? }
    struct Images: Decodable { let logos: [Logo]? }
    struct Season: Decodable { let season_number: Int }

    let id: Int
    let title: String?
    let name: String?
    let original_title: String?
    let original_name: String?
    let overview: String?
    let poster_path: String?
    let backdrop_path: String?
    let release_date: String?
    let first_air_date: String?
    let runtime: Int?
    let episode_run_time: [Int]?
    let vote_average: Double?
    let genres: [TMDBGenre]?
    let credits: TMDBCredits?
    let external_ids: ExternalIDs?
    let images: Images?
    let seasons: [Season]?
    let created_by: [TMDBCrewItem]?
    let recommendations: Recommendations?

    struct Recommendations: Decodable { let results: [TMDBRecommendation] }
}

extension TMDBService {
    /// Home row genres (English keys kept from the previous catalog) → TMDB genre ids.
    /// TV merges some genres (Action & Adventure, Sci-Fi & Fantasy, War & Politics).
    static func genreID(_ genre: String, type: MediaType) -> Int? {
        let movie = ["Action": 28, "Adventure": 12, "Animation": 16, "Comedy": 35, "Crime": 80,
                     "Documentary": 99, "Drama": 18, "Horror": 27, "Sci-Fi": 878, "Thriller": 53,
                     "Romance": 10749, "Family": 10751, "Fantasy": 14, "War": 10752, "History": 36,
                     "Mystery": 9648, "Music": 10402, "Western": 37]
        let tv = ["Action": 10759, "Adventure": 10759, "Animation": 16, "Comedy": 35, "Crime": 80,
                  "Documentary": 99, "Drama": 18, "Reality-TV": 10764, "Sci-Fi": 10765, "Thriller": 9648,
                  "Mystery": 9648, "Family": 10751, "Kids": 10762, "War": 10768, "Western": 37]
        return (type == .movie ? movie : tv)[genre]
    }

    /// TV genres that crowd the popularity sort with daily programmes nobody browses for: talk, news, soap.
    static let excludedTVGenres = "10767,10763,10766"

    /// Discover query of a home row. `key` is a genre (`"Action"`), a curated list (`"list:topRated"`) or nil
    /// for the most popular titles. Nil when the key means nothing for this type.
    static func catalogQuery(_ key: String?, type: MediaType, now: Date = Date()) -> [String: String]? {
        var query = ["sort_by": "popularity.desc", "vote_count.gte": "150", "include_adult": "false"]
        if type == .series { query["without_genres"] = excludedTVGenres }
        let dateField = type == .movie ? "primary_release_date" : "first_air_date"
        guard let key else { return query }
        guard key.hasPrefix("list:") else {
            guard let id = genreID(key, type: type) else { return nil }
            query["with_genres"] = String(id)
            return query
        }
        switch key.dropFirst("list:".count) {
        case "topRated":
            query["sort_by"] = "vote_average.desc"
            query["vote_count.gte"] = type == .movie ? "3000" : "800"
        case "recent":
            let yearAgo = Calendar(identifier: .gregorian).date(byAdding: .day, value: -365, to: now) ?? now
            query["\(dateField).gte"] = Self.isoDay(yearAgo)
            query["\(dateField).lte"] = Self.isoDay(now)
            query["vote_count.gte"] = "80"
        case "french":
            query["with_original_language"] = "fr"
            query["vote_count.gte"] = "50"
        case "hiddenGems":
            query["vote_average.gte"] = "7.5"
            query["vote_count.gte"] = "200"
            query["vote_count.lte"] = "1500"
        case "classics" where type == .movie:
            query["sort_by"] = "vote_average.desc"
            query["\(dateField).lte"] = "1995-12-31"
            query["vote_count.gte"] = "2500"
        case "korean" where type == .series:
            query["with_original_language"] = "ko"
            query["vote_count.gte"] = "50"
        case "anime" where type == .series:
            query["with_genres"] = "16"
            query["with_original_language"] = "ja"
            query["vote_count.gte"] = "50"
        case "miniseries" where type == .series:
            query["with_type"] = "2"
            query["vote_count.gte"] = "100"
        default:
            return nil
        }
        return query
    }

    private static func isoDay(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
    }

    static func path(for type: MediaType) -> String { type == .movie ? "movie" : "tv" }

    /// Episode id the stream extensions understand: `tt…:season:episode`.
    static func episodeID(imdbID: String?, tmdbID: Int, season: Int, episode: Int) -> String {
        "\(imdbID ?? "tmdb:\(tmdbID)"):\(season):\(episode)"
    }

    /// Prefers a logo in the UI language, then English, then a textless one.
    static func pickLogo(_ logos: [(path: String, language: String?)], language: String) -> String? {
        let lang = String(language.prefix(2)).lowercased()
        let pick = logos.first { $0.language == lang } ?? logos.first { $0.language == "en" } ?? logos.first { $0.language == nil }
        return pick.map { "https://image.tmdb.org/t/p/w500\($0.path)" }
    }

    /// `genre` is a genre or a curated list key (see `catalogQuery`).
    public func fetchPopular(type: MediaType, genre: String?, language: String, apiKey: String) async throws -> [MediaItem] {
        guard let query = Self.catalogQuery(genre, type: type) else { throw URLError(.unsupportedURL) }
        return try await fetchItems("discover/\(Self.path(for: type))", type: type, query: query, language: language, apiKey: apiKey)
    }

    /// `search/multi` (ADR 0046): films and series in TMDB's order of relevance, the people it matched, and whether
    /// a person came first.
    public func searchMulti(query: String, language: String, apiKey: String) async throws
        -> (titles: [MediaItem], people: [SearchPerson], firstIsPerson: Bool, closestTier: Int) {
        let page: TMDBPageResponse<TMDBMultiItem> = try await getJSON("search/multi", query: ["query": query, "include_adult": "false"],
                                                                      language: language, apiKey: apiKey)
        var ranked: [(item: MediaItem, tier: Int, popularity: Double)] = []
        var people: [SearchPerson] = []
        /// How close the best name came to the query (`SearchResults.relevanceTier`): 3 means none resembles it.
        var closestTier = 3
        for item in page.results {
            let tier = SearchResults.relevanceTier(query: query, name: item.title ?? item.name ?? "", originalName: item.original_title ?? item.original_name)
            switch item.media_type {
            case "movie":
                ranked.append((TMDBMovieItem(id: item.id, title: item.title, original_title: item.original_title, overview: item.overview,
                                            poster_path: item.poster_path, backdrop_path: item.backdrop_path,
                                            release_date: item.release_date, vote_average: item.vote_average).toMediaItem(),
                               tier, item.popularity ?? 0))
            case "tv":
                ranked.append((TMDBTVItem(id: item.id, name: item.name, original_name: item.original_name, overview: item.overview,
                                         poster_path: item.poster_path, backdrop_path: item.backdrop_path,
                                         first_air_date: item.first_air_date, vote_average: item.vote_average).toMediaItem(),
                               tier, item.popularity ?? 0))
            case "person":
                guard let name = item.name else { continue }
                let photo = item.profile_path.map { "https://image.tmdb.org/t/p/w276_and_h350_face\($0)" }
                people.append(SearchPerson(member: CastMember(id: "\(item.id)", name: name, photo: photo), department: item.known_for_department))
                closestTier = min(closestTier, tier)
            default:
                continue
            }
        }
        // Best known and closest in name first; a title without a poster is rarely the one wanted.
        let titles = ranked.sorted {
            let leftBare = $0.item.poster == nil, rightBare = $1.item.poster == nil
            if leftBare != rightBare { return rightBare }
            return SearchResults.relevanceScore(tier: $0.tier, popularity: $0.popularity)
                > SearchResults.relevanceScore(tier: $1.tier, popularity: $1.popularity)
        }.map(\.item)
        closestTier = min(closestTier, ranked.map(\.tier).min() ?? 3)
        return (titles, people, page.results.first?.media_type == "person", closestTier)
    }

    /// One page of `search/movie` or `search/tv`: « Voir tout » of a search (ADR 0072).
    public func searchPage(type: MediaType, query: String, page: Int, language: String, apiKey: String) async throws -> DiscoverPage {
        let path = "search/\(Self.path(for: type))"
        let parameters = ["query": query, "include_adult": "false", "page": "\(page)"]
        switch type {
        case .movie:
            let found: TMDBPageResponse<TMDBMovieItem> = try await getJSON(path, query: parameters, language: language, apiKey: apiKey)
            return DiscoverPage(items: found.results.map { $0.toMediaItem() }, page: found.page ?? page, totalPages: found.total_pages ?? page)
        case .series:
            let found: TMDBPageResponse<TMDBTVItem> = try await getJSON(path, query: parameters, language: language, apiKey: apiKey)
            return DiscoverPage(items: found.results.map { $0.toMediaItem() }, page: found.page ?? page, totalPages: found.total_pages ?? page)
        }
    }

    /// One page of `search/person`: « Voir tout » of a search's people (ADR 0072).
    public func searchPeople(query: String, page: Int, language: String, apiKey: String) async throws -> (people: [SearchPerson], totalPages: Int) {
        let found: TMDBPageResponse<TMDBMultiItem> = try await getJSON(
            "search/person", query: ["query": query, "include_adult": "false", "page": "\(page)"], language: language, apiKey: apiKey
        )
        let people = found.results.compactMap { item -> SearchPerson? in
            guard let name = item.name else { return nil }
            let photo = item.profile_path.map { "https://image.tmdb.org/t/p/w276_and_h350_face\($0)" }
            return SearchPerson(member: CastMember(id: "\(item.id)", name: name, photo: photo), department: item.known_for_department)
        }
        return (people, found.total_pages ?? page)
    }

    /// `search/company`: studios and producers, as hubs that open their catalog page.
    public func searchCompanies(query: String, language: String, apiKey: String) async throws -> [BrandHub] {
        let page: TMDBPageResponse<TMDBCompanyItem> = try await getJSON("search/company", query: ["query": query], language: language, apiKey: apiKey)
        return page.results.map { company in
            BrandHub(id: "company-\(company.id)", name: company.name, subtitle: "Studio", category: .studio,
                     querySource: .company(company.id), type: .movie, accentColorHex: "#FFFFFF", systemSymbol: "building.2",
                     logoPath: company.logo_path)
        }
    }

    public func search(type: MediaType, query: String, language: String, apiKey: String) async throws -> [MediaItem] {
        try await fetchItems("search/\(Self.path(for: type))", type: type, query: ["query": query, "include_adult": "false"], language: language, apiKey: apiKey)
    }

    /// Full title page. `id` is `tmdb:N` or an IMDb id (library entries saved before ADR 0026); it is kept as is.
    public func fetchTitle(id: String, type: MediaType, language: String, apiKey: String) async throws -> MediaDetail {
        guard let tmdbID = await resolveTMDBID(id: id, type: type, apiKey: apiKey) else { throw URLError(.fileDoesNotExist) }
        let lang2 = String(language.prefix(2)).lowercased()
        let detail: TMDBTitleDetail = try await getJSON("\(Self.path(for: type))/\(tmdbID)", query: [
            "append_to_response": "credits,external_ids,images,recommendations",
            "include_image_language": "\(lang2),en,null",
        ], language: language, apiKey: apiKey)

        let imdbID = detail.external_ids?.imdb_id.flatMap { $0.hasPrefix("tt") ? $0 : nil }
        // The seasons, the IMDb episode list and the platforms do not need each other: asked together, the page waits
        // for the slowest one instead of their sum.
        let providersEnabled = await MainActor.run { AppPreferences.shared.showWatchProviders }
        async let providersAnswer = providersEnabled
            ? fetchWatchProviders(tmdbID: tmdbID, type: type, region: Self.watchRegion(for: language), apiKey: apiKey)
            : []
        // Add-ons number episodes as IMDb does: follow it where TMDB splits the seasons differently (ADR 0048).
        async let imdbAnswer: [VideoItem]? = type == .series && imdbID != nil
            ? EpisodeNumbering.imdbEpisodes(imdbID: imdbID ?? "", baseURL: await MainActor.run { AuthService.shared.apiBaseURL },
                                            session: session)
            : nil
        var videos = type == .series
            ? await fetchEpisodes(tmdbID: tmdbID, imdbID: imdbID, seasons: detail.seasons?.map(\.season_number) ?? [], language: language, apiKey: apiKey)
            : nil
        let imdb = await imdbAnswer
        if let tmdbEpisodes = videos, imdbID != nil {
            videos = EpisodeNumbering.align(tmdb: tmdbEpisodes, imdb: imdb)
        }
        let providers = await providersAnswer
        let cast = Self.castMembers(from: detail.credits)
        let runtime = detail.runtime ?? detail.episode_run_time?.first
        let directors = Self.directors(crew: detail.credits?.crew ?? [], creators: detail.created_by ?? [])
        let recommendations = (detail.recommendations?.results ?? []).map { $0.toMediaItem(type: type) }

        return MediaDetail(
            id: id,
            name: Self.clean(detail.title ?? detail.name) ?? Self.clean(detail.original_title ?? detail.original_name) ?? (type == .movie ? "Film" : "Série"),
            type: type,
            poster: detail.poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" },
            background: detail.backdrop_path.map { "https://image.tmdb.org/t/p/original\($0)" },
            logo: Self.pickLogo((detail.images?.logos ?? []).map { ($0.file_path, $0.iso_639_1) }, language: language),
            description: Self.clean(detail.overview),
            releaseInfo: (detail.release_date ?? detail.first_air_date).flatMap { $0.count >= 4 ? String($0.prefix(4)) : nil },
            runtime: runtime.flatMap { $0 > 0 ? "\($0) min" : nil },
            imdbRating: detail.vote_average.flatMap { $0 > 0 ? String(format: "%.1f", $0) : nil },
            genres: detail.genres?.map(\.name),
            cast: cast.map(\.name),
            director: directors.isEmpty ? nil : directors.map(\.name),
            videos: videos,
            castMembers: cast.isEmpty ? nil : cast,
            watchProviders: providers.isEmpty ? nil : providers,
            directors: directors.isEmpty ? nil : directors,
            recommendations: recommendations.isEmpty ? nil : recommendations
        )
    }

    /// French credit label for a directing job, nil for any other crew job.
    /// At most this many episodes of a series is a guest role.
    static let guestEpisodeLimit = 2

    /// « Self », « Himself », « Self - Guest », « Lui-même »: a person appearing as themself.
    static func isSelfAppearance(_ character: String?) -> Bool {
        guard let character else { return false }
        let folded = character.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return ["self", "himself", "herself", "themselves", "themself", "lui-meme", "elle-meme"].contains { folded.hasPrefix($0) }
    }

    static func directorLabel(job: String?) -> String? {
        switch job?.lowercased() {
        case "director", "series director": "Réalisation"
        case "creator": "Création"
        default: nil
        }
    }

    /// Series creators first, then directors, each person once, as focusable people.
    fileprivate static func directors(crew: [TMDBCrewItem], creators: [TMDBCrewItem]) -> [CastMember] {
        var seen = Set<Int>()
        let labelled = creators.map { ($0, "Création") } + crew.compactMap { item in directorLabel(job: item.job).map { (item, $0) } }
        return labelled.filter { seen.insert($0.0.id).inserted }.map { item, label in
            CastMember(id: "\(item.id)", name: item.name, character: label,
                       photo: item.profile_path.map { "https://image.tmdb.org/t/p/w276_and_h350_face\($0)" })
        }
    }

    fileprivate static func castMembers(from credits: TMDBCredits?) -> [CastMember] {
        (credits?.cast ?? [])
            .sorted { ($0.order ?? 999) < ($1.order ?? 999) }
            .prefix(25)
            .map { item in
                CastMember(
                    id: "\(item.id)",
                    name: item.name,
                    character: item.character?.isEmpty == false ? item.character : nil,
                    photo: item.profile_path.map { "https://image.tmdb.org/t/p/w276_and_h350_face\($0)" }
                )
            }
    }

    private static func clean(_ text: String?) -> String? {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    /// When a title comes out, for the release calendar. A series costs one request whatever its length: TMDB returns
    /// every season in the same answer when asked with `append_to_response=season/1,season/2,…`. A film costs one too.
    /// `nil` when TMDB does not know the title or the network failed: the caller keeps what it had.
    public func fetchReleases(of item: MediaItem, region: String, language: String, apiKey: String, now: Date = Date()) async -> TitleReleases? {
        guard let tmdbID = await resolveTMDBID(id: item.id, type: item.type, apiKey: apiKey) else { return nil }
        switch item.type {
        case .movie: return await fetchMovieReleases(tmdbID: tmdbID, region: region, language: language, apiKey: apiKey, now: now)
        case .series: return await fetchSeriesReleases(tmdbID: tmdbID, language: language, apiKey: apiKey, now: now)
        }
    }

    private func fetchMovieReleases(tmdbID: Int, region: String, language: String, apiKey: String, now: Date) async -> TitleReleases? {
        struct Detail: Decodable {
            struct Dates: Decodable {
                struct Country: Decodable {
                    struct Release: Decodable { let type: Int?; let release_date: String? }
                    let iso_3166_1: String
                    let release_dates: [Release]
                }
                let results: [Country]
            }
            let title: String?
            let release_date: String?
            let status: String?
            let poster_path: String?
            let backdrop_path: String?
            let release_dates: Dates?
        }
        guard let detail: Detail = try? await getJSON("movie/\(tmdbID)", query: ["append_to_response": "release_dates"], language: language, apiKey: apiKey)
        else { return nil }
        // Theatrical (3) or premiere (2) in the viewer's country first, else TMDB's own date.
        let local = detail.release_dates?.results.first { $0.iso_3166_1 == region }?.release_dates
            .filter { [2, 3].contains($0.type ?? 0) }.compactMap { ReleaseCalendar.parseDay($0.release_date) }.min()
        let date = local ?? ReleaseCalendar.parseDay(detail.release_date)
        let today = ReleaseCalendar.day(of: now)
        return TitleReleases(
            tmdbID: tmdbID, name: detail.title, poster: detail.poster_path, backdrop: detail.backdrop_path,
            isFinished: detail.status == "Released" && (date.map { $0 < today } ?? false),
            movieDate: date, fetchedAt: now
        )
    }

    private func fetchSeriesReleases(tmdbID: Int, language: String, apiKey: String, now: Date) async -> TitleReleases? {
        struct Head: Decodable {
            struct Season: Decodable { let season_number: Int }
            let name: String?
            let status: String?
            let poster_path: String?
            let backdrop_path: String?
            let seasons: [Season]?
        }
        guard let head: Head = try? await getJSON("tv/\(tmdbID)", query: [:], language: language, apiKey: apiKey) else { return nil }
        // Specials (season 0) are not releases anyone waits for. TMDB takes 20 appended requests at most.
        let numbers = (head.seasons ?? []).map(\.season_number).filter { $0 > 0 }.sorted()
        var episodes: [TitleReleases.Episode] = []
        for chunk in stride(from: 0, to: numbers.count, by: 20).map({ Array(numbers[$0..<min($0 + 20, numbers.count)]) }) {
            let appended = chunk.map { "season/\($0)" }.joined(separator: ",")
            guard let data = try? await getData("tv/\(tmdbID)", query: ["append_to_response": appended], language: language, apiKey: apiKey),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            for number in chunk {
                guard let season = object["season/\(number)"] as? [String: Any],
                      let list = season["episodes"] as? [[String: Any]] else { continue }
                for item in list {
                    guard let episode = item["episode_number"] as? Int,
                          let day = ReleaseCalendar.parseDay(item["air_date"] as? String) else { continue }
                    episodes.append(TitleReleases.Episode(season: number, number: episode, name: item["name"] as? String, date: day))
                }
            }
        }
        let ended = ["Ended", "Canceled"].contains(head.status ?? "")
        return TitleReleases(
            tmdbID: tmdbID, name: head.name, poster: head.poster_path, backdrop: head.backdrop_path,
            isFinished: ended, episodes: episodes, fetchedAt: now
        )
    }

    private func resolveTMDBID(id: String, type: MediaType, apiKey: String) async -> Int? {
        if id.hasPrefix("tmdb:") { return Int(id.dropFirst(5)) }
        guard id.hasPrefix("tt"),
              let find: TMDBFindResponse = try? await getJSON("find/\(id)", query: ["external_source": "imdb_id"], language: "en", apiKey: apiKey)
        else { return nil }
        return type == .movie ? find.movie_results?.first?.id : find.tv_results?.first?.id
    }

    /// Every season (specials included, like the previous catalog), fetched concurrently and returned in order.
    private func fetchEpisodes(tmdbID: Int, imdbID: String?, seasons: [Int], language: String, apiKey: String) async -> [VideoItem] {
        await withTaskGroup(of: [VideoItem].self) { group in
            for season in seasons {
                group.addTask {
                    guard let detail: TMDBSeasonDetail = try? await getJSON("tv/\(tmdbID)/season/\(season)", query: [:], language: language, apiKey: apiKey)
                    else { return [] }
                    return (detail.episodes ?? []).map { episode in
                        VideoItem(
                            id: Self.episodeID(imdbID: imdbID, tmdbID: tmdbID, season: season, episode: episode.episode_number),
                            name: episode.name,
                            season: season,
                            number: episode.episode_number,
                            episode: episode.episode_number,
                            overview: Self.clean(episode.overview),
                            thumbnail: episode.still_path.map { "https://image.tmdb.org/t/p/w500\($0)" },
                            released: episode.air_date
                        )
                    }
                }
            }
            var all: [VideoItem] = []
            for await batch in group { all += batch }
            return all.sorted { ($0.season, $0.episodeNumber) < ($1.season, $1.episodeNumber) }
        }
    }

    private func fetchItems(_ path: String, type: MediaType, query: [String: String], language: String, apiKey: String) async throws -> [MediaItem] {
        switch type {
        case .movie:
            let page: TMDBPageResponse<TMDBMovieItem> = try await getJSON(path, query: query, language: language, apiKey: apiKey)
            return page.results.map { $0.toMediaItem() }
        case .series:
            let page: TMDBPageResponse<TMDBTVItem> = try await getJSON(path, query: query, language: language, apiKey: apiKey)
            return page.results.map { $0.toMediaItem() }
        }
    }

    private func getData(_ path: String, query: [String: String], language: String, apiKey: String) async throws -> Data {
        guard !apiKey.isEmpty, var components = URLComponents(string: "https://api.themoviedb.org/3/\(path)") else {
            throw URLError(.userAuthenticationRequired)
        }
        components.queryItems = [URLQueryItem(name: "api_key", value: apiKey), URLQueryItem(name: "language", value: Self.tmdbLanguageCode(language))]
            + query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, response) = try await request(url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw HTTPError(status: status) }
        return data
    }

    private func getJSON<T: Decodable>(_ path: String, query: [String: String], language: String, apiKey: String) async throws -> T {
        guard !apiKey.isEmpty, var components = URLComponents(string: "https://api.themoviedb.org/3/\(path)") else {
            throw URLError(.userAuthenticationRequired)
        }
        components.queryItems = [URLQueryItem(name: "api_key", value: apiKey), URLQueryItem(name: "language", value: Self.tmdbLanguageCode(language))]
            + query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { throw URLError(.badURL) }
        let (data, response) = try await request(url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard status == 200 else { throw HTTPError(status: status) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
