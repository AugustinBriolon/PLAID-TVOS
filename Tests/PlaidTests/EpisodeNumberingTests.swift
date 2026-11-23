import Testing
@testable import Plaid

struct EpisodeNumberingTests {
    private func episode(_ id: String, _ season: Int, _ number: Int, _ day: String, _ name: String? = nil) -> VideoItem {
        VideoItem(id: id, name: name, season: season, number: number, episode: number, released: day)
    }

    /// Hell's Paradise: TMDB has one season of 25, IMDb two of 13 and 12.
    @Test func followsTheAddOnNumberingAndKeepsTheLocalizedText() {
        let tmdb = (1...25).map { n in
            episode("tt13911284:1:\(n)", 1, n, n <= 13 ? "2023-04-\(String(format: "%02d", n))" : "2026-01-\(String(format: "%02d", n - 13))", "FR \(n)")
        } + [episode("tt13911284:0:1", 0, 1, "2026-01-01", "Spécial")]
        let cinemeta = (1...13).map { episode("tt13911284:1:\($0)", 1, $0, "2023-04-\(String(format: "%02d", $0))T14:45:00.000Z", "EN") }
            + (1...12).map { episode("tt13911284:2:\($0)", 2, $0, "2026-01-\(String(format: "%02d", $0))T15:00:00.000Z", "EN") }
            + [episode("tt13911284:0:1", 0, 1, "2026-01-01T00:00:00.000Z", "Special EN")]
        let aligned = EpisodeNumbering.align(tmdb: tmdb, cinemeta: cinemeta)
        #expect(aligned.count == 26)
        let firstOfSeasonTwo = aligned.first { $0.season == 2 && $0.episodeNumber == 1 }
        #expect(firstOfSeasonTwo?.id == "tt13911284:2:1")
        #expect(firstOfSeasonTwo?.name == "FR 14") // TMDB's French title, matched by air date
        // The special airs the day season 2 starts and stays a special.
        #expect(aligned.first { $0.season == 0 }?.name == "Spécial")
        #expect(Set(aligned.map(\.season)) == [0, 1, 2])
        #expect(firstOfSeasonTwo?.formerID == "tt13911284:1:14")
        #expect(aligned.first { $0.season == 1 && $0.episodeNumber == 1 }?.formerID == nil) // same id, nothing to move
    }

    @Test func keepsTMDBWhenTheNumberingAgrees() {
        let tmdb = [episode("tt1:1:1", 1, 1, "2020-01-01", "Un"), episode("tt1:1:2", 1, 2, "2020-01-08", "Deux")]
        let cinemeta = [episode("tt1:1:1", 1, 1, "2020-01-01", "One"), episode("tt1:1:2", 1, 2, "2020-01-08", "Two")]
        #expect(EpisodeNumbering.align(tmdb: tmdb, cinemeta: cinemeta) == tmdb)
        #expect(EpisodeNumbering.align(tmdb: tmdb, cinemeta: nil) == tmdb)
    }

    @Test func aDayApartIsTheSameBroadcast() {
        #expect(EpisodeNumbering.sameDay("2026-01-11", "2026-01-10T23:30:00.000Z"))
        #expect(!EpisodeNumbering.sameDay("2026-01-11", "2026-01-14"))
        #expect(!EpisodeNumbering.sameDay(nil, "2026-01-14"))
    }
}
