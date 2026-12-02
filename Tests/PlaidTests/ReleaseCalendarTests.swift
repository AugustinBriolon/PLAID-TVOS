import Foundation
import Testing
@testable import Plaid

struct ReleaseCalendarTests {
    private func day(_ text: String) -> Date { ReleaseCalendar.parseDay(text)! }

    @Test func aMonthOpensOnItsNextReleaseThenItsFirst() {
        let days = [day("2026-12-01"), day("2026-12-06"), day("2026-12-13"), day("2027-01-03")]
        // This month: the next release from today, not the one already out.
        #expect(ReleaseCalendar.openingDay(of: day("2026-12-01"), among: days, today: day("2026-12-04")) == day("2026-12-06"))
        // Every release of the month is past: its first one.
        #expect(ReleaseCalendar.openingDay(of: day("2026-12-01"), among: days, today: day("2027-02-01")) == day("2026-12-01"))
        // Nothing that month: today when the month holds it, else its 1st.
        #expect(ReleaseCalendar.openingDay(of: day("2026-11-01"), among: days, today: day("2026-12-04")) == day("2026-11-01"))
        #expect(ReleaseCalendar.openingDay(of: day("2027-03-01"), among: days, today: day("2027-03-09")) == day("2027-03-09"))
    }

    @Test func weeksStartOnMonday() {
        // 2026-12-03 is a Thursday, 2026-11-30 the Monday before; a Sunday belongs to the week that ends on it.
        #expect(ReleaseCalendar.weekStart(of: day("2026-12-03")) == day("2026-11-30"))
        #expect(ReleaseCalendar.weekStart(of: day("2026-11-30")) == day("2026-11-30"))
        #expect(ReleaseCalendar.weekStart(of: day("2026-12-06")) == day("2026-11-30"))
        #expect(ReleaseCalendar.weekStart(of: day("2026-12-07")) == day("2026-12-07"))
    }

    @Test func theViewersDayIsTheDayOnTheirOwnClock() {
        // 23:30 UTC on 1 December is already 2 December in Paris, and still 1 December in New York.
        let instant = Date(timeIntervalSince1970: 1_796_167_800)
        var paris = Calendar(identifier: .gregorian); paris.timeZone = TimeZone(identifier: "Europe/Paris")!
        var newYork = Calendar(identifier: .gregorian); newYork.timeZone = TimeZone(identifier: "America/New_York")!
        #expect(ReleaseCalendar.parseDay("2026-12-01") != nil)
        #expect(ReleaseCalendar.day(of: instant, in: paris) == day("2026-12-02"))
        #expect(ReleaseCalendar.day(of: instant, in: newYork) == day("2026-12-01"))
    }

    @Test func aWeekHoldingThe1stBelongsToThatMonth() {
        // The week of Monday 30 Nov 2026 holds Tuesday 1 Dec: it ends in December, so December's title shows there.
        #expect(ReleaseCalendar.titleMonth(topWeek: day("2026-11-30")) == day("2026-12-01"))
        #expect(ReleaseCalendar.titleMonth(topWeek: day("2026-12-07")) == day("2026-12-01"))
        // Monday 2026-06-01 starts June: the week before it is May's.
        #expect(ReleaseCalendar.titleMonth(topWeek: day("2026-06-01")) == day("2026-06-01"))
        #expect(ReleaseCalendar.titleMonth(topWeek: day("2026-05-25")) == day("2026-05-01"))
    }

    @Test func anArrowAlwaysLandsOnTheNeighbouringMonthAndNeverStalls() {
        let range = ReleaseCalendar.monthRange(earliest: nil, latest: nil, today: day("2026-12-03"))
        var top = ReleaseCalendar.weekStart(of: day("2026-12-03"))
        var seen: [Date] = []
        // Forty-eight presses forward: each one moves exactly one month.
        for _ in 0..<48 {
            top = ReleaseCalendar.arrowTarget(from: top, step: 1, in: range)
            seen.append(ReleaseCalendar.titleMonth(topWeek: top))
        }
        for (previous, next) in zip(seen, seen.dropFirst()) {
            #expect(next == ReleaseCalendar.month(1, from: previous), "\(previous) -> \(next)")
        }
        // And back: the same months in the other direction.
        for _ in 0..<48 { top = ReleaseCalendar.arrowTarget(from: top, step: -1, in: range) }
        #expect(ReleaseCalendar.titleMonth(topWeek: top) == day("2026-12-01"))
    }

    @Test func theRangeReachesDecadesBackAndYearsAheadSoNoArrowMeetsAWall() {
        let range = ReleaseCalendar.monthRange(earliest: nil, latest: nil, today: day("2026-12-03"))
        #expect(range.lowerBound <= day("1996-12-01") && range.upperBound >= day("2031-12-01"))
        // A film older than the default window still fits.
        let old = ReleaseCalendar.monthRange(earliest: day("1962-10-05"), latest: nil, today: day("2026-12-03"))
        #expect(old.lowerBound == day("1962-10-01"))
        #expect(ReleaseCalendar.weeks(in: range).first == ReleaseCalendar.weekStart(of: range.lowerBound))
    }

    @Test func theWeeksAreContiguousMondaysCoveringTheWholeRange() {
        let range = ReleaseCalendar.monthRange(earliest: nil, latest: nil, today: day("2026-12-03"))
        let weeks = ReleaseCalendar.weeks(in: range)
        #expect(weeks.count > 52 * 30)
        for (a, b) in zip(weeks, weeks.dropFirst()) { #expect(ReleaseCalendar.addingDays(7, to: a) == b) }
        #expect(weeks.allSatisfy { Calendar.utc.component(.weekday, from: $0) == 2 })
    }

    @Test func aMonthGridStartsOnMondayWithOneCellPerDay() {
        let december = ReleaseCalendar.monthCells(containing: day("2026-12-15"))
        #expect(december.count == 1 + 31)
        #expect(december[0] == nil && december[1] == day("2026-12-01") && december.last! == day("2026-12-31"))
        #expect(ReleaseCalendar.monthCells(containing: day("2026-06-10")).first! == day("2026-06-01"))
        #expect(ReleaseCalendar.monthCells(containing: day("2028-02-10")).count == 1 + 29)
    }

    @Test func wordingIsFrench() {
        let today = day("2026-12-03")
        #expect(ReleaseCalendar.monthTitle(day("2026-12-15")) == "décembre 2026")
        #expect(ReleaseCalendar.dayLabel(today, today: today) == "Aujourd'hui")
        #expect(ReleaseCalendar.dayLabel(day("2026-12-04"), today: today) == "Demain")
        #expect(ReleaseCalendar.dayLabel(day("2026-12-02"), today: today) == "Hier")
        #expect(ReleaseCalendar.dayLabel(day("2026-12-06"), today: today).hasPrefix("Dimanche"))
        #expect(ReleaseCalendar.fullDay(today) == "Jeudi 3 décembre 2026")
        #expect(ReleaseCalendar.shortMonth(day("2026-12-01")) == "déc.")
    }
}

struct CalendarEntryTests {
    private let series = MediaItem(id: "tt1", name: "", type: .series)
    private let film = MediaItem(id: "tt2", name: "Un film", type: .movie)
    private func day(_ text: String) -> Date { ReleaseCalendar.parseDay(text)! }

    @Test func aSeriesGivesOneEntryPerEpisodeWearingTMDBsNameWhenTheLibraryHasNone() {
        let releases = TitleReleases(tmdbID: 1, name: "The Gilded Age", poster: "/p.jpg", backdrop: "/b.jpg", isFinished: false,
                                     episodes: [.init(season: 4, number: 6, name: "Épisode 6", date: day("2026-12-06")),
                                                .init(season: 4, number: 7, name: "Le bal", date: day("2026-12-13"))],
                                     fetchedAt: Date())
        let entries = ReleaseCalendar.entries(for: series, releases: releases)
        #expect(entries.count == 2 && entries.allSatisfy { $0.title.name == "The Gilded Age" })
        #expect(entries[0].title.poster == "https://image.tmdb.org/t/p/w500/p.jpg")
        // The placeholder title only repeats the number: dropped.
        #expect(entries[0].detail == "S4E6" && entries[1].detail == "S4E7 · Le bal")
        #expect(entries[0].id != entries[1].id)
    }

    @Test func aFilmGivesOneEntryOrNoneWhenNoDateIsKnown() {
        let dated = TitleReleases(tmdbID: 2, name: nil, poster: nil, backdrop: nil, isFinished: true, movieDate: day("2014-11-05"), fetchedAt: Date())
        let entries = ReleaseCalendar.entries(for: film, releases: dated)
        #expect(entries.map(\.date) == [day("2014-11-05")] && entries[0].detail == "Sortie du film" && !entries[0].isEpisode)
        let undated = TitleReleases(tmdbID: 2, name: nil, poster: nil, backdrop: nil, isFinished: false, fetchedAt: Date())
        #expect(ReleaseCalendar.entries(for: film, releases: undated).isEmpty)
    }

    @Test func theUpcomingRowKeepsEpisodesOfTheNextMonthOnly() {
        let episodes = (0..<50).map { offset in
            CalendarEntry(title: series, kind: .episode(season: 1, number: offset + 1, name: nil),
                          date: ReleaseCalendar.addingDays(offset - 5, to: day("2026-12-03")))
        }
        let movie = CalendarEntry(title: film, kind: .movie, date: day("2026-12-10"))
        let upcoming = ReleaseCalendar.upcoming(episodes + [movie], from: day("2026-12-03"))
        #expect(upcoming.count == 30)
        #expect(upcoming.first?.date == day("2026-12-03") && upcoming.last?.date == day("2027-01-01"))
        #expect(upcoming.allSatisfy { $0.isEpisode }, "films are in the calendar, not in the episodes row")
    }

    @Test func entriesAreGroupedByDayAndSortedByTitle() {
        let b = CalendarEntry(title: MediaItem(id: "b", name: "B", type: .series), kind: .episode(season: 1, number: 1, name: nil), date: day("2026-12-06"))
        let a = CalendarEntry(title: MediaItem(id: "a", name: "A", type: .movie), kind: .movie, date: day("2026-12-06"))
        #expect(ReleaseCalendar.byDay([b, a])[day("2026-12-06")]?.map(\.title.name) == ["A", "B"])
    }
}

struct ReleaseStoreTests {
    private let now = Date(timeIntervalSince1970: 1_796_000_000)
    private func releases(_ id: Int, finished: Bool, age: TimeInterval) -> TitleReleases {
        TitleReleases(tmdbID: id, name: nil, poster: nil, backdrop: nil, isFinished: finished, fetchedAt: now.addingTimeInterval(-age))
    }

    @Test func finishedTitlesAreNeverAskedAgainAndRunningOnesAfterTwelveHours() {
        let items = [MediaItem(id: "done", name: "", type: .movie), MediaItem(id: "running", name: "", type: .series),
                     MediaItem(id: "old", name: "", type: .series), MediaItem(id: "new", name: "", type: .series)]
        let stored = ["done": releases(1, finished: true, age: 900 * 86_400),
                      "running": releases(2, finished: false, age: 3600),
                      "old": releases(3, finished: false, age: 13 * 3600)]
        #expect(ReleaseStore.stale(items: items, stored: stored, now: now).map(\.id) == ["old", "new"])
    }

    @Test func whatIsSavedIsReadBackPerProfile() {
        let defaults = UserDefaults(suiteName: "tests.releases.\(UUID().uuidString)")!
        let one = UUID(), two = UUID()
        ReleaseStore(profileID: one, defaults: defaults).save(["tt1": releases(1, finished: true, age: 0)])
        #expect(ReleaseStore(profileID: one, defaults: defaults).load()["tt1"]?.tmdbID == 1)
        #expect(ReleaseStore(profileID: two, defaults: defaults).load().isEmpty)
    }
}

@MainActor
struct ReleaseCalendarModelTests {
    private struct Service: MediaProviding {
        var releases: [String: TitleReleases]
        var asked: AskLog
        func fetchCatalog(type: MediaType, genre: String?) async throws -> [MediaItem] { [] }
        func searchCatalog(type: MediaType, query: String) async throws -> [MediaItem] { [] }
        func fetchDetails(type: MediaType, id: String) async throws -> MediaDetail { throw StubError() }
        func fetchStreams(type: MediaType, id: String, extensionBaseURLs: [String]) async -> [StreamItem] { [] }
        func fetchReleases(of items: [MediaItem]) async -> [String: TitleReleases] {
            await asked.record(items.map(\.id))
            return releases.filter { pair in items.contains { $0.id == pair.key } }
        }
    }

    actor AskLog { private(set) var batches: [[String]] = []; func record(_ ids: [String]) { batches.append(ids) } }

    private func releases(finished: Bool) -> TitleReleases {
        TitleReleases(tmdbID: 1, name: "Série", poster: nil, backdrop: nil, isFinished: finished,
                      episodes: [.init(season: 1, number: 1, name: nil, date: ReleaseCalendar.parseDay("2026-12-06")!)], fetchedAt: Date())
    }

    @Test func theSecondOpeningShowsKeptDatesAndAsksTMDBForNothingWhenAllAreFinished() async {
        let defaults = UserDefaults(suiteName: "tests.model.\(UUID().uuidString)")!
        _ = defaults
        let log = AskLog()
        let item = MediaItem(id: "tt1", name: "Série", type: .series)
        let profile = UUID()
        let store = ReleaseStore(profileID: profile)
        store.save([:])
        let model = ReleaseCalendarModel(service: Service(releases: ["tt1": releases(finished: true)], asked: log))
        await model.load(items: [item], profileID: profile)
        #expect(model.entries.count == 1)
        let again = ReleaseCalendarModel(service: Service(releases: [:], asked: log))
        await again.load(items: [item], profileID: profile)
        #expect(again.entries.count == 1, "shown from the store at once")
        #expect(await log.batches.count == 1, "the finished series was not asked again")
        store.save([:])
    }

    @Test func aTitleTMDBCannotAnswerForIsCountedNotInvented() async {
        let log = AskLog()
        let profile = UUID()
        let model = ReleaseCalendarModel(service: Service(releases: [:], asked: log))
        await model.load(items: [MediaItem(id: "tt404", name: "Inconnu", type: .movie)], profileID: profile)
        #expect(model.entries.isEmpty && model.missingCount == 1)
        ReleaseStore(profileID: profile).save([:])
    }

    @Test func theLibraryIsCappedAndTheFilmsComeFirst() {
        let list = (0..<150).map { MediaItem(id: "m\($0)", name: "", type: .movie) }
        let followed = ReleaseCalendarModel.followed(myList: list, inProgress: [MediaItem(id: "s", name: "", type: .series), MediaItem(id: "m1", name: "", type: .movie)])
        #expect(followed.count == ReleaseCalendarModel.limit)
        #expect(followed.first?.id == "m0")
        let small = ReleaseCalendarModel.followed(myList: [MediaItem(id: "a", name: "", type: .series)],
                                                  inProgress: [MediaItem(id: "a", name: "", type: .series), MediaItem(id: "m", name: "", type: .movie)])
        #expect(small.map(\.id) == ["a"], "in-progress films are not followed, series are deduplicated")
    }
}
