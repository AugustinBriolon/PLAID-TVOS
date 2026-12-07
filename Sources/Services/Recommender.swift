import Foundation

/// "Pourrait vous plaire" (ADR 0031): ranks the titles TMDB recommends from what a profile watched and liked.
/// Pure functions: the view model does the fetching.
enum Recommender {
    /// A title whose recommendations are asked for, and how much they count.
    struct Seed: Equatable {
        let item: MediaItem
        let weight: Double
    }

    static let maxSeeds = 6
    static let maxResults = 20
    /// Below this share of a film or an episode, a title was tried, not watched.
    static let minimumWatchedFraction = 0.2
    static let likedWeight = 1.5
    /// A liked title this old counts half: an opinion from years ago (a Letterboxd import) says less than last month's.
    static let likedHalfLife: TimeInterval = 2 * 365 * 86_400
    /// A liked title never counts less than a recent watch.
    static let minimumLikedWeight = 0.75

    /// `likedWeight`, halved every `likedHalfLife` since the opinion was given.
    static func likedWeight(givenAt date: Date, now: Date) -> Double {
        let age = max(0, now.timeIntervalSince(date))
        return max(minimumLikedWeight, likedWeight * pow(0.5, age / likedHalfLife))
    }

    /// Liked titles first, then the most recently watched ones; a disliked title never seeds.
    /// `scope` keeps one type: a film's recommendations are films, a series' are series.
    static func seeds(progress: [PlaybackProgress], feedback: [FeedbackEntry], scope: MediaType?, now: Date = Date()) -> [Seed] {
        let inScope = { (item: MediaItem) in scope == nil || item.type == scope }
        let disliked = Set(feedback.filter { $0.value == .disliked }.map(\.id))
        let liked = feedback
            .filter { $0.value == .liked && inScope($0.item) }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map { Seed(item: $0.item, weight: likedWeight(givenAt: $0.updatedAt, now: now)) }
        let likedIDs = Set(liked.map(\.item.id))

        // One entry per title: its most recent progress that counts as watched.
        let watched = Dictionary(grouping: progress.filter { $0.fraction >= minimumWatchedFraction }, by: \.item.id)
            .compactMap { $0.value.max { $0.updatedAt < $1.updatedAt } }
            .filter { inScope($0.item) && !disliked.contains($0.item.id) && !likedIDs.contains($0.item.id) }
            .sorted { $0.updatedAt > $1.updatedAt }
            .enumerated()
            .map { Seed(item: $0.element.item, weight: max(0.4, 1 - 0.15 * Double($0.offset))) }

        return Array((liked + watched).prefix(maxSeeds))
    }

    /// Scores each recommended title by the seeds that suggest it (a title several seeds agree on rises),
    /// drops the excluded ones and returns the best first.
    static func rank(_ lists: [(seed: Seed, recommendations: [MediaItem])], excluding excluded: [MediaItem]) -> [MediaItem] {
        let excludedIDs = Set(excluded.map(\.id))
        // shortcut: the same title can carry a TMDB id in one place and an IMDb id in another, so it is also
        // matched by type and name; replace with id aliases if two different titles of one name ever collide.
        let excludedNames = Set(excluded.map(nameKey))
        var scores: [String: Double] = [:]
        var firstSeen: [MediaItem] = []
        for (seed, recommendations) in lists {
            for (index, item) in recommendations.enumerated() {
                guard !excludedIDs.contains(item.id), !excludedNames.contains(nameKey(item)) else { continue }
                let position = 1 - 0.5 * Double(index) / Double(max(recommendations.count, 1))
                if scores[item.id] == nil { firstSeen.append(item) }
                scores[item.id, default: 0] += seed.weight * position
            }
        }
        // `sorted` is not stable: ties keep the order the titles were first suggested in.
        let order = Dictionary(uniqueKeysWithValues: firstSeen.enumerated().map { ($0.element.id, $0.offset) })
        return Array(firstSeen.sorted {
            let (a, b) = (scores[$0.id] ?? 0, scores[$1.id] ?? 0)
            return a != b ? a > b : (order[$0.id] ?? 0) < (order[$1.id] ?? 0)
        }.prefix(maxResults))
    }

    private static func nameKey(_ item: MediaItem) -> String {
        "\(item.type.rawValue)|\(item.name.lowercased())"
    }
}
