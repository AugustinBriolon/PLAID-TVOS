import Foundation
import Testing
@testable import Plaid

/// "Pourrait vous plaire" (ADR 0031): which titles seed the row, and how the answers are ranked.
@MainActor
struct RecommenderTests {
    private let clock = TestClock()

    private func watched(_ item: MediaItem, fraction: Double = 0.95) -> PlaybackProgress {
        PlaybackProgress(item: item, video: nil, position: fraction * 100, duration: 100, updatedAt: clock.now())
    }

    private func opinion(_ item: MediaItem, _ value: TitleFeedback) -> FeedbackEntry {
        FeedbackEntry(item: item, value: value, updatedAt: clock.now())
    }

    @Test func likedTitlesSeedFirstThenTheMostRecentlyWatched() {
        let progress = [watched(movie("old")), watched(movie("recent"))]
        let seeds = Recommender.seeds(progress: progress, feedback: [opinion(movie("loved"), .liked)], scope: nil, now: clock.now())
        #expect(seeds.map(\.item.id) == ["loved", "recent", "old"])
        #expect(abs(seeds[0].weight - Recommender.likedWeight) < 0.01)
        #expect(seeds[1].weight > seeds[2].weight)
    }

    @Test func anOldLikeCountsLessThanARecentOneButStaysAboveAWatch() {
        let now = clock.now()
        let years = { (n: Double) in now.addingTimeInterval(-n * 365 * 86_400) }
        #expect(Recommender.likedWeight(givenAt: now, now: now) == Recommender.likedWeight)
        #expect(abs(Recommender.likedWeight(givenAt: years(2), now: now) - Recommender.likedWeight / 2) < 0.001)
        #expect(Recommender.likedWeight(givenAt: years(10), now: now) == Recommender.minimumLikedWeight)
        // Imported from Letterboxd: the film liked last month seeds before the one liked in 2016.
        let feedback = [FeedbackEntry(item: movie("2016"), value: .liked, updatedAt: years(10)),
                        FeedbackEntry(item: movie("lastMonth"), value: .liked, updatedAt: years(0.08))]
        let seeds = Recommender.seeds(progress: [], feedback: feedback, scope: nil, now: now)
        #expect(seeds.map(\.item.id) == ["lastMonth", "2016"])
        #expect(seeds[0].weight > seeds[1].weight)
    }

    @Test func aTitleBarelyStartedOrDislikedNeverSeeds() {
        let progress = [watched(movie("tried"), fraction: 0.05), watched(movie("hated")), watched(movie("seen"))]
        let seeds = Recommender.seeds(progress: progress, feedback: [opinion(movie("hated"), .disliked)], scope: nil)
        #expect(seeds.map(\.item.id) == ["seen"])
    }

    @Test func seedsFollowTheTabTypeAndStopAtTheLimit() {
        let films = (1...10).map { watched(movie("m\($0)")) }
        let seeds = Recommender.seeds(progress: films + [watched(show("s1"))], feedback: [], scope: .movie)
        #expect(seeds.count == Recommender.maxSeeds)
        #expect(seeds.allSatisfy { $0.item.type == .movie })
        #expect(Recommender.seeds(progress: films, feedback: [], scope: .series).isEmpty)
    }

    @Test func oneEntryPerSeriesHoweverManyEpisodesWereWatched() {
        let series = show("tt1")
        let episodes = (1...3).map {
            PlaybackProgress(item: series, video: VideoItem(id: "tt1:1:\($0)", name: nil, season: 1, number: $0), position: 95, duration: 100, updatedAt: clock.now())
        }
        #expect(Recommender.seeds(progress: episodes, feedback: [], scope: nil).map(\.item.id) == ["tt1"])
    }

    @Test func aTitleSeveralSeedsAgreeOnComesFirst() {
        let a = Recommender.Seed(item: movie("a"), weight: 1)
        let b = Recommender.Seed(item: movie("b"), weight: 0.85)
        let ranked = Recommender.rank([
            (seed: a, recommendations: [movie("x", "X"), movie("shared", "Shared")]),
            (seed: b, recommendations: [movie("shared", "Shared"), movie("y", "Y")]),
        ], excluding: [])
        #expect(ranked.map(\.id) == ["shared", "x", "y"])
    }

    @Test func watchedDislikedAndSeedTitlesAreLeftOutEvenUnderAnotherID() {
        let seed = Recommender.Seed(item: movie("a"), weight: 1)
        let ranked = Recommender.rank([
            (seed: seed, recommendations: [movie("seen", "Vu"), movie("tmdb:9", "Détesté"), movie("new", "Nouveau"), show("s", "Vu")]),
        ], excluding: [movie("seen", "Vu"), movie("tt9", "Détesté")])
        // The disliked film is known under its IMDb id; the series named like a watched film is another title.
        #expect(ranked.map(\.id) == ["new", "s"])
    }

    @Test func noMoreThanTheMaximumAndNothingFromNothing() {
        let seed = Recommender.Seed(item: movie("a"), weight: 1)
        let many = (1...40).map { movie("r\($0)", "R\($0)") }
        #expect(Recommender.rank([(seed: seed, recommendations: many)], excluding: []).count == Recommender.maxResults)
        #expect(Recommender.rank([], excluding: []).isEmpty)
    }

    @Test func theRowAsksEachSeedOnceAndReRanksWhenATitleIsDisliked() async {
        var service = StubService()
        service.details["seen"] = MediaDetail(id: "seen", name: "Vu", type: .movie, recommendations: [movie("r1", "Un"), movie("r2", "Deux")])
        let model = ForYouViewModel(service: service)
        let progress = [watched(movie("seen", "Vu"))]

        await model.refresh(progress: progress, feedback: [], scope: nil)
        #expect(model.items.map(\.id) == ["r1", "r2"])

        await model.refresh(progress: progress, feedback: [opinion(movie("r1", "Un"), .disliked)], scope: nil)
        #expect(model.items.map(\.id) == ["r2"])

        // A new profile has watched nothing: no row rather than a filler list.
        await model.refresh(progress: [], feedback: [], scope: nil)
        #expect(model.items.isEmpty)
    }

    @Test func aSeedTMDBCannotAnswerForLeavesTheOthersStanding() async {
        var service = StubService()
        service.details["ok"] = MediaDetail(id: "ok", name: "Ok", type: .movie, recommendations: [movie("r1", "Un")])
        let model = ForYouViewModel(service: service)
        await model.refresh(progress: [watched(movie("ok", "Ok")), watched(movie("down", "Panne"))], feedback: [], scope: nil)
        #expect(model.items.map(\.id) == ["r1"])
    }
}
