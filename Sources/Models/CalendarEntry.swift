import Foundation

/// One line of the release calendar: an episode of a series, or a film's release.
public struct CalendarEntry: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case episode(season: Int, number: Int, name: String?)
        case movie
    }

    /// The title as the library knows it, with TMDB's name and artwork where the library has none.
    public let title: MediaItem
    public let kind: Kind
    /// The day it comes out, as midnight UTC (TMDB gives days, not instants).
    public let date: Date

    public init(title: MediaItem, kind: Kind, date: Date) {
        self.title = title
        self.kind = kind
        self.date = date
    }

    public var id: String {
        switch kind {
        case .episode(let season, let number, _): "\(title.id):\(season):\(number)"
        case .movie: "\(title.id):movie"
        }
    }

    public var isEpisode: Bool {
        if case .episode = kind { return true }
        return false
    }

    /// « S4E6 », for an episode.
    public var code: String? {
        if case .episode(let season, let number, _) = kind { return "S\(season)E\(number)" }
        return nil
    }

    /// The episode's own title, unless it is TMDB's placeholder (« Épisode 6 »), which only repeats the number.
    public var episodeName: String? {
        guard case .episode(_, _, let name?) = kind, !name.isEmpty,
              name.range(of: #"^(épisode|episode)\s*\d+$"#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        return name
    }

    /// « S4E6 · Titre de l'épisode », « Sortie du film ».
    public var detail: String {
        switch kind {
        case .episode: [code, episodeName].compactMap { $0 }.joined(separator: " · ")
        case .movie: "Sortie du film"
        }
    }
}

/// What TMDB says about when one title comes out: everything the calendar needs and nothing more, so it can be
/// kept on the device and shown again without a request.
public struct TitleReleases: Codable, Equatable, Sendable {
    public struct Episode: Codable, Equatable, Sendable {
        public let season: Int
        public let number: Int
        public let name: String?
        public let date: Date

        public init(season: Int, number: Int, name: String?, date: Date) {
            self.season = season
            self.number = number
            self.name = name
            self.date = date
        }
    }

    public var tmdbID: Int
    public var name: String?
    public var poster: String?
    public var backdrop: String?
    /// The dates cannot change any more (an ended series, a film already out): no need to ask again.
    public var isFinished: Bool
    /// A film's release in the viewer's country, else its first release anywhere.
    public var movieDate: Date?
    public var episodes: [Episode]
    public var fetchedAt: Date

    public init(tmdbID: Int, name: String?, poster: String?, backdrop: String?, isFinished: Bool,
                movieDate: Date? = nil, episodes: [Episode] = [], fetchedAt: Date) {
        self.tmdbID = tmdbID
        self.name = name
        self.poster = poster
        self.backdrop = backdrop
        self.isFinished = isFinished
        self.movieDate = movieDate
        self.episodes = episodes
        self.fetchedAt = fetchedAt
    }

    /// Worth asking TMDB again: a finished title never is, the others after `interval`.
    public func isFresh(at now: Date, interval: TimeInterval) -> Bool {
        isFinished || now.timeIntervalSince(fetchedAt) < interval
    }
}
