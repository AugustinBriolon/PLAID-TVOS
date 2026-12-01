import Foundation
import Testing
@testable import Plaid

struct UpcomingEpisodeTests {
    private let today = UpcomingEpisode.parseDay("2026-12-01")!
    private func episode(_ name: String, _ day: String) -> UpcomingEpisode {
        UpcomingEpisode(series: MediaItem(id: "tt\(name)", name: name, type: .series), season: 2, episode: 3, name: nil,
                        airDate: UpcomingEpisode.parseDay(day)!)
    }

    @Test func theAgendaKeepsTheNextMonthSoonestFirst() {
        let agenda = UpcomingEpisode.agenda([episode("B", "2026-12-04"), episode("A", "2026-12-04"), episode("Old", "2026-11-30"),
                                             episode("Far", "2027-02-01"), episode("Now", "2026-12-01")], from: today)
        #expect(agenda.map(\.series.name) == ["Now", "A", "B"])
    }

    @Test func dayLabelsReadNaturally() {
        #expect(UpcomingEpisode.dayLabel(today, today: today) == "Aujourd'hui")
        #expect(UpcomingEpisode.dayLabel(UpcomingEpisode.parseDay("2026-12-02")!, today: today) == "Demain")
        #expect(UpcomingEpisode.dayLabel(UpcomingEpisode.parseDay("2026-12-04")!, today: today).hasPrefix("Vendredi"))
        #expect(episode("X", "2026-12-04").code == "S2E3")
    }

    @Test func followedSeriesAreDeduplicatedAndMoviesLeftOut() {
        let series = MediaItem(id: "tt1", name: "S", type: .series)
        let movie = MediaItem(id: "tt2", name: "M", type: .movie)
        #expect(UpcomingViewModel.followed(myList: [series, movie], inProgress: [series]).map(\.id) == ["tt1"])
    }
}
