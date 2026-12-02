import Foundation
import Testing
@testable import Plaid

/// What one evaluation of the iPhone calendar's body costs while the months are paged, on a library as big as a real
/// one: three long-running series (about 2,000 episodes). A frame at 120 Hz is 8.3 ms, for everything.
struct CalendarPerformanceTests {
    static let today = ReleaseCalendar.parseDay("2026-12-02")!

    static let entries: [CalendarEntry] = (0..<3).flatMap { show in
        let title = MediaItem(id: "tmdb:\(show)", name: "Série \(show)", type: .series)
        return (0..<700).map { index in
            CalendarEntry(title: title, kind: .episode(season: index / 22 + 1, number: index % 22 + 1, name: nil),
                          date: ReleaseCalendar.addingDays(-7 * index + show, to: today))
        }
    }

    /// The body as it was: the entries grouped again for every read (the days, each day's list, each page's dots).
    static func bodyBefore(month: Date) -> Int {
        var work = 0
        let days = { ReleaseCalendar.byDay(entries).keys.filter { Calendar.utc.isDate($0, equalTo: month, toGranularity: .month) }.sorted() }
        work += days().count + days().count + days().count
        for day in days() { work += ReleaseCalendar.byDay(entries)[day]?.count ?? 0 }
        for _ in 0..<3 { work += Set(ReleaseCalendar.byDay(entries).keys).count }
        return work
    }

    /// The body now: the same reads, from an index built once.
    static func bodyAfter(month: Date, index: ReleaseCalendar.Index) -> Int {
        var work = index.days(in: month).count * 3
        for day in index.days(in: month) { work += index.byDay[day]?.count ?? 0 }
        for _ in 0..<3 { work += index.releaseDays.count }
        return work
    }

    @Test func pagingCostsAFractionOfAFrame() {
        let month = ReleaseCalendar.monthStart(of: Self.today)
        let index = ReleaseCalendar.Index(entries: Self.entries, today: Self.today)
        #expect(Self.bodyAfter(month: month, index: index) == Self.bodyBefore(month: month)) // same answers
        let clock = ContinuousClock()
        let before = clock.measure { for _ in 0..<10 { _ = Self.bodyBefore(month: month) } } / 10
        let after = clock.measure { for _ in 0..<10 { _ = Self.bodyAfter(month: month, index: index) } } / 10
        let build = clock.measure { _ = ReleaseCalendar.Index(entries: Self.entries, today: Self.today) }
        print("calendar body before: \(before), after: \(after), index built once: \(build)")
        // Relative, so a busy machine does not fail it: the paged body must stay far below the old one.
        #expect(after * 20 < before)
    }

    @Test func indexMatchesTheGrouping() {
        let index = ReleaseCalendar.Index(entries: Self.entries, today: Self.today)
        let month = ReleaseCalendar.monthStart(of: Self.today)
        let expected = ReleaseCalendar.byDay(Self.entries).keys.filter { Calendar.utc.isDate($0, equalTo: month, toGranularity: .month) }.sorted()
        #expect(index.days(in: month) == expected)
        #expect(index.months.first! <= ReleaseCalendar.monthStart(of: Self.entries.map(\.date).min()!))
        #expect(index.months.contains(ReleaseCalendar.month(60, from: month)))
        #expect(index.nextRelease(from: Self.today).map { $0 >= Self.today } == true)
    }

    /// Home asks for « Reprendre la lecture » on every focus move: with a full history (200 entries) the answer must
    /// not be worked out again each time.
    @MainActor @Test func continueWatchingIsNotRecomputedPerRead() {
        let store = LibraryStore(defaults: UserDefaults(suiteName: "perf-\(UUID())")!)
        for index in 0..<200 {
            let series = MediaItem(id: "tmdb:\(index % 40)", name: "Série \(index % 40)", type: .series)
            store.updateProgress(item: series, video: VideoItem(id: "tt\(index % 40):1:\(index)", season: 1, episode: index),
                                 position: 10, duration: 100)
        }
        let clock = ContinuousClock()
        let first = clock.measure { _ = store.continueWatching() }
        let repeated = clock.measure { for _ in 0..<100 { _ = store.continueWatching() } } / 100
        print("continueWatching first: \(first), repeated: \(repeated)")
        #expect(store.continueWatching().count == 40)
        #expect(repeated * 5 < first)
        // A new play is seen at once.
        store.updateProgress(item: MediaItem(id: "tmdb:999", name: "Nouveau", type: .movie), video: nil, position: 10, duration: 100)
        #expect(store.continueWatching().first?.item.id == "tmdb:999")
        #expect(store.continueWatching(type: .movie).count == 1)
    }
}
