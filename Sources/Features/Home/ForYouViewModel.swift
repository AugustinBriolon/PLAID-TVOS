import Foundation
import Observation

/// The "Pourrait vous plaire" row: asks TMDB what it recommends from the profile's seeds and ranks the answers.
@MainActor
@Observable
final class ForYouViewModel {
    static let title = "Pourrait vous plaire"

    private(set) var items: [MediaItem] = []

    @ObservationIgnored private let service: MediaProviding
    /// Recommendations already fetched, by seed id: a like or a dislike re-ranks without asking TMDB again.
    @ObservationIgnored private var fetched: [String: [MediaItem]] = [:]

    init(service: MediaProviding = MediaService()) {
        self.service = service
    }

    /// No watched or liked title yet means no row: nothing is shown rather than a filler list.
    func refresh(progress: [PlaybackProgress], feedback: [FeedbackEntry], scope: MediaType?) async {
        let seeds = Recommender.seeds(progress: progress, feedback: feedback, scope: scope)
        guard !seeds.isEmpty else { items = []; return }

        let missing = seeds.map(\.item).filter { fetched[$0.id] == nil }
        let loaded = await withTaskGroup(of: (String, [MediaItem]?).self) { group in
            for item in missing {
                group.addTask { [service] in
                    (item.id, try? await service.fetchDetails(type: item.type, id: item.id).recommendations ?? [])
                }
            }
            var collected: [String: [MediaItem]] = [:]
            // A seed whose request failed is left out and asked again at the next refresh.
            for await (id, recommendations) in group { if let recommendations { collected[id] = recommendations } }
            return collected
        }
        guard !Task.isCancelled else { return }
        fetched.merge(loaded) { _, new in new }

        let excluded = progress.map(\.item) + feedback.map(\.item) + seeds.map(\.item)
        let lists = seeds.compactMap { seed in fetched[seed.item.id].map { (seed: seed, recommendations: $0) } }
        items = Recommender.rank(lists, excluding: excluded).filter { scope == nil || $0.type == scope }
    }
}
