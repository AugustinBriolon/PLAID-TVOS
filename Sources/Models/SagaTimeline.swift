import Foundation

/// A saga seen as a universe: every title that belongs to its story, films, series, shorts and games, with the order
/// to watch them in (ADR 0044). The data is generated from `scripts/saga-timelines/universes.json`, checked against
/// TMDB, into `SagaTimelineData.swift`; TMDB has no story order of its own.
public struct SagaTimeline: Equatable, Sendable {
    public enum Form: String, Sendable {
        case film, series, short, special
    }

    /// How much a title matters to the story, for sagas whose order says so.
    public enum Importance: String, Sendable {
        case essential, major, important, bonus, storyBonus

        public var label: String {
            switch self {
            case .essential: "Indispensable"
            case .major: "Très importante"
            case .important: "Importante"
            case .bonus: "Bonus"
            case .storyBonus: "Bonus narratif"
            }
        }
    }

    /// A game that carries part of the story: shown in the order, nothing to open or play.
    public struct Game: Hashable, Sendable {
        public let slug: String
        public let name: String
        public let overview: String
    }

    public struct Entry: Hashable, Sendable {
        /// nil for a game.
        public let tmdbID: Int?
        public let type: MediaType
        public let form: Form?
        /// Set when the order splits a series by season.
        public let season: Int?
        /// TMDB's release date, a season's air date for a season: "yyyy-MM-dd".
        public let released: String
        public let importance: Importance?
        public let game: Game?

        static func title(_ id: Int, _ type: MediaType, form: Form, season: Int? = nil, released: String,
                          importance: Importance? = nil) -> Entry {
            Entry(tmdbID: id, type: type, form: form, season: season, released: released, importance: importance, game: nil)
        }

        static func game(_ slug: String, name: String, released: String, overview: String, importance: Importance? = nil) -> Entry {
            Entry(tmdbID: nil, type: .movie, form: nil, season: nil, released: released, importance: importance,
                  game: Game(slug: slug, name: name, overview: overview))
        }

        /// « Film », « Série · Saison 2 », « Court métrage », « Épisode spécial », « Jeu vidéo ».
        public var kindLabel: String {
            if game != nil { return "Jeu vidéo" }
            switch form {
            case .series: return ["Série", season.map { "Saison \($0)" }].compactMap { $0 }.joined(separator: " · ")
            case .short: return "Court métrage"
            case .special: return "Épisode spécial"
            case .film, nil: return "Film"
            }
        }

        public var releaseYear: String { String(released.prefix(4)) }
    }

    public let key: String
    /// The TMDB collections whose page opens this universe.
    public let collections: [Int]
    /// The universe's own name when it is wider than its collection: « Univers Marvel », « La Terre du Milieu ».
    public let title: String?
    /// Replaces the collection's overview when that one only covers part of the universe.
    public let overview: String?
    /// A word on which order to pick, shown under the choice: Star Wars is best discovered in release order.
    public let advice: String?
    /// « Ordre de l'histoire » for a chronology, « Ordre conseillé » for a recommended first viewing.
    public let storyLabel: String
    /// Where the order comes from, kept for the next update.
    public let source: String
    public let entries: [Entry]

    /// The same titles by release date; ties keep the story order.
    public var releaseOrder: [Entry] {
        entries.enumerated().sorted { ($0.element.released, $0.offset) < ($1.element.released, $1.offset) }.map(\.element)
    }

    /// « 1 film », « 12 films », « 68 titres »: a list of films only counts films, a mix of forms (series, shorts,
    /// games) counts titles. The one wording of a saga's count, on its card and on its page.
    public static func countLabel(_ count: Int, allFilms: Bool) -> String {
        "\(count) \(allFilms ? "film" : "titre")\(count > 1 ? "s" : "")"
    }

    /// The count of what this universe's page lists: `listed` once its titles are loaded (a title TMDB did not return
    /// is left out of the list, so out of the count too), every entry before that.
    public func countLabel(listed: Int? = nil) -> String {
        Self.countLabel(listed ?? entries.count, allFilms: entries.allSatisfy { $0.form == .film })
    }

    /// The universe a TMDB collection opens, or nil when its page simply lists the collection in release order.
    public static func forCollection(_ collectionID: Int) -> SagaTimeline? {
        all.first { $0.collections.contains(collectionID) }
    }
}
