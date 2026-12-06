import Foundation
import Testing
@testable import Plaid

struct EpisodeAlertsTests {
    private let paris: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()

    private func episode(_ series: String, _ season: Int, _ number: Int, on day: String, name: String? = nil) -> CalendarEntry {
        CalendarEntry(title: MediaItem(id: series, name: series == "tmdb:456" ? "Les Simpson" : "NCIS", type: .series),
                      kind: .episode(season: season, number: number, name: name), date: ReleaseCalendar.parseDay(day)!)
    }

    /// 2026-12-06 08:00 in Paris.
    private var morning: Date { paris.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 8))! }

    @Test func anEpisodeIsAnnouncedAtNineOnItsDay() {
        let alerts = EpisodeAlerts.plan([episode("tmdb:456", 38, 11, on: "2026-12-13", name: "Le retour")], now: morning, calendar: paris)
        #expect(alerts.count == 1)
        #expect(alerts[0].title == "Les Simpson")
        #expect(alerts[0].body == "S38E11 · Le retour est disponible aujourd’hui.")
        #expect(alerts[0].fireDate == DateComponents(year: 2026, month: 12, day: 13, hour: 9))
        #expect(alerts[0].season == 38)
    }

    @Test func todayCountsUntilNineThenNot() {
        let today = [episode("tmdb:456", 38, 10, on: "2026-12-06")]
        #expect(EpisodeAlerts.plan(today, now: morning, calendar: paris).count == 1)
        let tenOClock = paris.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 10))!
        #expect(EpisodeAlerts.plan(today, now: tenOClock, calendar: paris).isEmpty)
        #expect(EpisodeAlerts.plan([episode("tmdb:456", 38, 9, on: "2026-11-29")], now: morning, calendar: paris).isEmpty)
    }

    @Test func twoEpisodesOfOneSeriesOnOneDayAreOneReminder() {
        let alerts = EpisodeAlerts.plan([episode("tmdb:456", 1, 2, on: "2026-12-10"), episode("tmdb:456", 1, 1, on: "2026-12-10"),
                                         episode("tmdb:4614", 24, 8, on: "2026-12-10")], now: morning, calendar: paris)
        #expect(alerts.count == 2)
        #expect(alerts.contains { $0.body == "2 nouveaux épisodes aujourd’hui (S1E1, S1E2)." })
        // Planned again, the same reminder keeps its id: the system replaces it instead of adding one.
        #expect(alerts.map(\.id) == EpisodeAlerts.plan([episode("tmdb:4614", 24, 8, on: "2026-12-10"),
                                                        episode("tmdb:456", 1, 1, on: "2026-12-10")], now: morning, calendar: paris).map(\.id))
    }

    @Test func onlyTheNearestFitAndFilmsAreLeftOut() {
        let many = (1...30).map { episode("tmdb:456", 1, $0, on: String(format: "2027-01-%02d", $0)) }
            + (1...30).map { episode("tmdb:4614", 1, $0, on: String(format: "2026-12-%02d", $0 + 1)) }
        let film = CalendarEntry(title: MediaItem(id: "tmdb:1", name: "Film", type: .movie), kind: .movie,
                                 date: ReleaseCalendar.parseDay("2026-12-08")!)
        let alerts = EpisodeAlerts.plan(many + [film], now: morning, calendar: paris, limit: 10)
        #expect(alerts.count == 10)
        #expect(alerts.allSatisfy { $0.titleID == "tmdb:4614" })
        // 2–5 December are past at 08:00 on the 6th; the 6th still goes off at 9.
        #expect(alerts.first?.fireDate.day == 6)
    }

    @Test func filmsWhenAskedAndMutedTitlesNever() {
        let film = CalendarEntry(title: MediaItem(id: "tmdb:1", name: "Avengers", type: .movie), kind: .movie,
                                 date: ReleaseCalendar.parseDay("2026-12-16")!)
        let entries = [film, episode("tmdb:456", 38, 11, on: "2026-12-13"), episode("tmdb:4614", 24, 9, on: "2026-12-14")]
        let both = EpisodeAlerts.plan(entries, now: morning, series: true, movies: true, muted: ["tmdb:4614"], calendar: paris)
        #expect(both.map(\.titleID) == ["tmdb:456", "tmdb:1"])
        #expect(both.last?.body == "Le film sort aujourd’hui.")
        #expect(both.last?.mediaType == .movie)
        let filmsOnly = EpisodeAlerts.plan(entries, now: morning, series: false, movies: true, calendar: paris)
        #expect(filmsOnly.map(\.titleID) == ["tmdb:1"])
    }
}
