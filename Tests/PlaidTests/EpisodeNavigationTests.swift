import Foundation
import Testing
@testable import Plaid

struct EpisodeNavigationTests {
    let episodes = [episode(2, 1), episode(0, 1), episode(1, 2), episode(1, 1)]

    @Test func ordersSeasonsWithSpecialsLast() {
        #expect(episodes.inWatchOrder.map(\.id) == ["tt1:1:1", "tt1:1:2", "tt1:2:1", "tt1:0:1"])
        #expect(episodes.firstEpisode?.id == "tt1:1:1")
    }

    @Test func nextEpisodeCrossesSeasonsButNotIntoSpecials() {
        #expect(episodes.episode(after: episode(1, 2))?.id == "tt1:2:1")
        #expect(episodes.episode(after: episode(2, 1)) == nil)
    }

    @Test func anEpisodeStillToComeIsNotNext() {
        let today = Date(timeIntervalSince1970: 1_796_472_000) // 2026-12-05 12:00 UTC
        let aired = VideoItem(id: "a", season: 1, number: 1, released: "2026-12-05T00:00:00.000Z")
        let upcoming = VideoItem(id: "b", season: 1, number: 2, released: "2026-12-12T00:00:00.000Z")
        #expect(aired.hasAired(by: today))
        #expect(!upcoming.hasAired(by: today))
        // No date: the catalog leaves it out for old episodes, so it counts as out.
        #expect(episode(1, 3).hasAired(by: today))

        let announced = VideoItem(id: "c", season: 1, number: 2, released: "2999-01-01T00:00:00.000Z")
        let session = PlaybackSession(item: MediaItem(id: "tt1", name: "Série", type: .series), video: aired,
                                      episodes: [aired, announced], candidates: [], resumePosition: nil)
        #expect(session.nextEpisode == nil)
        let pastSession = PlaybackSession(item: MediaItem(id: "tt1", name: "Série", type: .series), video: episode(1, 1),
                                          episodes: [episode(1, 1), episode(1, 2)], candidates: [], resumePosition: nil)
        #expect(pastSession.nextEpisode?.id == "tt1:1:2")
    }

    @Test func showsWithOnlySpecialsStillHaveAFirstEpisode() {
        #expect([episode(0, 1)].firstEpisode?.id == "tt1:0:1")
    }
}
