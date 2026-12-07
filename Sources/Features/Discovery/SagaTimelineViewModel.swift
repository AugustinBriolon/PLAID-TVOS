import Foundation
import Observation

/// One title of a saga page, in whichever order is shown.
struct SagaEntry: Identifiable, Hashable {
    let item: MediaItem
    /// « Film », « Série · Saison 2 », « Jeu vidéo »; nil on a plain collection page.
    let kind: String?
    /// « Indispensable », « Bonus »… when the saga's order grades its titles.
    let importance: String?
    /// A game has no page to open.
    let opensTitle: Bool
    /// The season this entry stands for, when the order splits a series by season: its page opens on it.
    var season: Int? = nil
    var id: String { "\(item.type.rawValue)|\(item.id)|\(kind ?? "")" }

    /// The line above the title: number, kind, year, importance.
    func caption(number: Int) -> String {
        ["\(number)", kind ?? "Film", item.releaseInfo, importance].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The two orders a saga page can show (ADR 0044).
enum SagaOrder: Hashable {
    case release, story
}

/// Loads a universe's titles once, then serves them in release order or in the universe's own order.
@MainActor
@Observable
final class SagaTimelineViewModel {
    let timeline: SagaTimeline
    private(set) var storyEntries: [SagaEntry] = []
    private(set) var releaseEntries: [SagaEntry] = []
    private(set) var state: LoadState = .idle
    @ObservationIgnored private let service: MediaProviding

    init(timeline: SagaTimeline, service: MediaProviding = MediaService()) {
        self.timeline = timeline
        self.service = service
    }

    func entries(_ order: SagaOrder) -> [SagaEntry] {
        order == .story ? storyEntries : releaseEntries
    }

    /// « 68 titres · 2008–2026 », « 9 films · 1977–2026 »: once loaded, the count is that of the titles listed.
    var summary: String? {
        Self.summary(of: timeline, listed: state == .loaded ? storyEntries.count : nil)
    }

    nonisolated static func summary(of timeline: SagaTimeline, listed: Int?) -> String? {
        guard let first = timeline.releaseOrder.first?.releaseYear, let last = timeline.releaseOrder.last?.releaseYear else { return nil }
        return timeline.countLabel(listed: listed) + " · " + (first == last ? first : "\(first)–\(last)")
    }

    func load() async {
        guard state == .idle || state.isFailure else { return }
        state = .loading
        let language = AppPreferences.shared.metadataLanguage
        var fetched: [MediaType: [MediaItem]] = [:]
        for type in MediaType.allCases {
            var seen = Set<Int>()
            // A series split by season appears twice in the order but is fetched once.
            let ids = timeline.entries.compactMap { $0.type == type ? $0.tmdbID : nil }.filter { seen.insert($0).inserted }
            guard !ids.isEmpty else { continue }
            fetched[type] = await service.fetchCuratedTitles(tmdbIDs: ids, type: type, language: language)
        }
        storyEntries = Self.assemble(timeline.entries, fetched: fetched)
        releaseEntries = Self.assemble(timeline.releaseOrder, fetched: fetched)
        state = storyEntries.isEmpty ? .failed("Impossible de charger les titres de la saga.") : .loaded
    }

    /// Puts fetched titles in the given order; a title TMDB did not return is left out, a game is drawn from the data.
    nonisolated static func assemble(_ entries: [SagaTimeline.Entry], fetched: [MediaType: [MediaItem]]) -> [SagaEntry] {
        let byKey = Dictionary(fetched.flatMap { type, items in items.map { ("\(type.rawValue)|\($0.id)", $0) } },
                               uniquingKeysWith: { first, _ in first })
        return entries.compactMap { entry in
            let importance = entry.importance?.label
            if let game = entry.game {
                let item = MediaItem(id: "game:\(game.slug)", name: game.name, type: .movie, description: game.overview,
                                     releaseInfo: entry.releaseYear)
                return SagaEntry(item: item, kind: entry.kindLabel, importance: importance, opensTitle: false)
            }
            guard let id = entry.tmdbID, let item = byKey["\(entry.type.rawValue)|tmdb:\(id)"] else { return nil }
            // A season shows its own year, not the series' first one.
            let dated = entry.season == nil ? item : MediaItem(
                id: item.id, name: item.name, type: item.type, poster: item.poster, background: item.background, logo: item.logo,
                description: item.description, releaseInfo: entry.releaseYear, runtime: item.runtime,
                imdbRating: item.imdbRating, genres: item.genres)
            return SagaEntry(item: dated, kind: entry.kindLabel, importance: importance, opensTitle: true, season: entry.season)
        }
    }
}
