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

struct UpcomingCalendarTests {
    private func day(_ text: String) -> Date { UpcomingEpisode.parseDay(text)! }
    private func episode(_ name: String, _ date: String, _ number: Int = 1) -> UpcomingEpisode {
        UpcomingEpisode(series: MediaItem(id: "tt\(name)", name: name, type: .series), season: 1, episode: number, name: nil, airDate: day(date))
    }

    @Test func episodesAreGroupedByDayInOrderAndByTitleWithinADay() {
        let days = UpcomingEpisode.days([episode("B", "2026-12-06"), episode("A", "2026-12-06"), episode("C", "2026-12-02")])
        #expect(days.map(\.date) == [day("2026-12-02"), day("2026-12-06")])
        #expect(days[1].episodes.map(\.series.name) == ["A", "B"])
    }

    @Test func aMonthGridStartsOnMondayAndHasOneCellPerDay() {
        // 1 December 2026 is a Tuesday: one empty cell before it.
        let december = UpcomingEpisode.monthCells(containing: day("2026-12-15"))
        #expect(december.count == 1 + 31)
        #expect(december.first! == nil && december[1] == day("2026-12-01") && december.last! == day("2026-12-31"))
        // 1 June 2026 is a Monday: no padding. February 2028 has 29 days.
        #expect(UpcomingEpisode.monthCells(containing: day("2026-06-10")).first! == day("2026-06-01"))
        #expect(UpcomingEpisode.monthCells(containing: day("2028-02-10")).count == 1 + 29)
    }

    @Test func theMonthTitleIsFrench() {
        #expect(UpcomingEpisode.monthTitle(day("2026-12-15")) == "décembre 2026")
    }
}

struct UpcomingEpisodeNameTests {
    private func named(_ name: String?) -> UpcomingEpisode {
        UpcomingEpisode(series: MediaItem(id: "tt1", name: "S", type: .series), season: 1, episode: 6, name: name, airDate: Date())
    }

    @Test func aPlaceholderTitleIsDroppedAndARealOneKept() {
        #expect(named("Épisode 6").displayName == nil)
        #expect(named("episode 12").displayName == nil)
        #expect(named("").displayName == nil && named(nil).displayName == nil)
        #expect(named("Sonnez les cloches").displayName == "Sonnez les cloches")
        #expect(named("Épisode final").displayName == "Épisode final")
    }
}
