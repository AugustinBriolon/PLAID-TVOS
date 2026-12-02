import Foundation

extension Calendar {
    /// Gregorian, UTC, Monday first: the calendar's days are TMDB's dates read as they are, on every device.
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }()
}

/// Date arithmetic of the release calendar, pure so both screens and the tests share it. Every day is midnight UTC.
public enum ReleaseCalendar {
    // MARK: Days

    /// The viewer's day for an instant, in their own time zone, as midnight UTC: at 00:30 in Paris it is already
    /// tomorrow, whatever UTC says.
    public static func day(of instant: Date, in calendar: Calendar = .current) -> Date {
        let parts = calendar.dateComponents([.year, .month, .day], from: instant)
        return Calendar.utc.date(from: parts) ?? Calendar.utc.startOfDay(for: instant)
    }

    /// TMDB's « 2026-12-04 », or the start of a longer timestamp.
    public static func parseDay(_ text: String?) -> Date? {
        guard let text, text.count >= 10 else { return nil }
        var strategy = Date.ISO8601FormatStyle().year().month().day()
        strategy.timeZone = TimeZone(identifier: "UTC")!
        return try? Date(String(text.prefix(10)), strategy: strategy)
    }

    public static func addingDays(_ days: Int, to day: Date) -> Date {
        Calendar.utc.date(byAdding: .day, value: days, to: day) ?? day
    }

    // MARK: Entries

    /// A title's entries: its episodes or its film release, wearing TMDB's name and artwork where the library has none.
    public static func entries(for item: MediaItem, releases: TitleReleases) -> [CalendarEntry] {
        let shown = MediaItem(
            id: item.id, name: item.name.isEmpty ? releases.name ?? "" : item.name, type: item.type,
            poster: item.poster ?? releases.poster.map { "https://image.tmdb.org/t/p/w500\($0)" },
            background: item.background ?? releases.backdrop.map { "https://image.tmdb.org/t/p/w1280\($0)" },
            logo: item.logo, description: item.description, releaseInfo: item.releaseInfo,
            runtime: item.runtime, imdbRating: item.imdbRating, genres: item.genres
        )
        switch item.type {
        case .movie:
            return releases.movieDate.map { [CalendarEntry(title: shown, kind: .movie, date: $0)] } ?? []
        case .series:
            return releases.episodes.map {
                CalendarEntry(title: shown, kind: .episode(season: $0.season, number: $0.number, name: $0.name), date: $0.date)
            }
        }
    }

    public static func byDay(_ entries: [CalendarEntry]) -> [Date: [CalendarEntry]] {
        Dictionary(grouping: entries, by: \.date).mapValues { $0.sorted { ($0.title.name, $0.id) < ($1.title.name, $1.id) } }
    }

    /// What the calendar reads while its months are paged, built once per list of releases: grouping them again for
    /// every read cost more than a frame on a big library (ADR 0073).
    public struct Index: Sendable {
        public let byDay: [Date: [CalendarEntry]]
        public let releaseDays: Set<Date>
        /// Every month the pages go through (`monthRange`).
        public let months: [Date]
        private let daysByMonth: [Date: [Date]]

        public init(entries: [CalendarEntry], today: Date) {
            byDay = ReleaseCalendar.byDay(entries)
            releaseDays = Set(byDay.keys)
            daysByMonth = Dictionary(grouping: releaseDays.sorted(), by: ReleaseCalendar.monthStart(of:))
            let range = ReleaseCalendar.monthRange(earliest: daysByMonth.keys.min(), latest: daysByMonth.keys.max(), today: today)
            var list: [Date] = [], cursor = range.lowerBound
            while cursor <= range.upperBound {
                list.append(cursor)
                cursor = ReleaseCalendar.month(1, from: cursor)
            }
            months = list
        }

        /// The days of `month` with a release, in order.
        public func days(in month: Date) -> [Date] { daysByMonth[ReleaseCalendar.monthStart(of: month)] ?? [] }

        public func nextRelease(from today: Date) -> Date? { releaseDays.filter { $0 >= today }.min() }
    }

    /// The episodes still to air within `days` from `today`, soonest first: what the « Prochains épisodes » row shows.
    public static func upcoming(_ entries: [CalendarEntry], from today: Date, days: Int = 30) -> [CalendarEntry] {
        let end = addingDays(days, to: today)
        return entries.filter { $0.isEpisode && $0.date >= today && $0.date < end }
            .sorted { ($0.date, $0.title.name, $0.id) < ($1.date, $1.title.name, $1.id) }
    }

    // MARK: Weeks and months

    public static func weekStart(of day: Date) -> Date {
        let sinceMonday = (Calendar.utc.component(.weekday, from: day) + 5) % 7
        return addingDays(-sinceMonday, to: Calendar.utc.startOfDay(for: day))
    }

    /// The day a month opens on: its next release from `today`, else its first release (a past month), else today when
    /// the month holds it, else its 1st. Every day takes focus (ADR 0069), so there is always one.
    public static func openingDay(of month: Date, among days: [Date], today: Date) -> Date {
        let start = monthStart(of: month)
        let inMonth = days.filter { Calendar.utc.isDate($0, equalTo: start, toGranularity: .month) }
        if let release = inMonth.filter({ $0 >= today }).min() ?? inMonth.min() { return release }
        return Calendar.utc.isDate(today, equalTo: start, toGranularity: .month) ? today : start
    }

    public static func monthStart(of day: Date) -> Date {
        Calendar.utc.dateInterval(of: .month, for: day)?.start ?? day
    }

    /// The first of the month `step` months from the one holding `day`.
    public static func month(_ step: Int, from day: Date) -> Date {
        Calendar.utc.date(byAdding: .month, value: step, to: monthStart(of: day)) ?? day
    }

    /// The months the calendar scrolls through: `yearsBefore` back from today (further if an entry is older) and
    /// `yearsAfter` ahead, so an arrow never meets a wall in practice. Fixed when the calendar opens: rows added
    /// above the viewer's position later would make the page jump.
    public static func monthRange(earliest: Date?, latest: Date?, today: Date, yearsBefore: Int = 30, yearsAfter: Int = 5) -> ClosedRange<Date> {
        let low = min(earliest ?? .distantFuture, month(-12 * yearsBefore, from: today))
        let high = max(latest ?? .distantPast, month(12 * yearsAfter, from: today))
        return monthStart(of: low)...monthStart(of: high)
    }

    /// Mondays from the range's first week to its last.
    public static func weeks(in range: ClosedRange<Date>) -> [Date] {
        let end = month(1, from: range.upperBound)
        var weeks: [Date] = []
        var week = weekStart(of: range.lowerBound)
        while week < end {
            weeks.append(week)
            week = addingDays(7, to: week)
        }
        return weeks
    }

    /// The month a scrolled list is « in »: the one holding the last day of its top week. The week that holds a
    /// month's 1st always ends in that month, so a month's first week is « in » it and an arrow can land there.
    public static func titleMonth(topWeek: Date) -> Date { monthStart(of: addingDays(6, to: topWeek)) }

    /// Where an arrow goes: the week holding the 1st of the neighbouring month, kept inside the range.
    public static func arrowTarget(from topWeek: Date, step: Int, in range: ClosedRange<Date>) -> Date {
        let target = month(step, from: titleMonth(topWeek: topWeek))
        return weekStart(of: min(max(target, range.lowerBound), range.upperBound))
    }


    /// The cells of a month grid starting on Monday: `nil` pads the first row, then one entry per day.
    public static func monthCells(containing date: Date) -> [Date?] {
        let calendar = Calendar.utc
        guard let month = calendar.dateInterval(of: .month, for: date),
              let count = calendar.range(of: .day, in: .month, for: date)?.count else { return [] }
        let weekday = (calendar.component(.weekday, from: month.start) + 5) % 7
        return Array(repeating: nil, count: weekday) + (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: month.start) }
    }

    // MARK: Wording

    /// « décembre 2026 ».
    public static func monthTitle(_ date: Date) -> String {
        format(Date.FormatStyle().month(.wide).year(), date)
    }

    /// « déc. », for the first of a month.
    public static func shortMonth(_ date: Date) -> String {
        format(Date.FormatStyle().month(.abbreviated), date)
    }

    /// « Jeudi 3 décembre ».
    public static func fullDayWithoutYear(_ date: Date) -> String {
        let text = format(Date.FormatStyle().weekday(.wide).day().month(.wide), date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// « Décembre »: the month's name as a title, its year (`year`) beside it in a quieter colour.
    public static func monthName(_ date: Date) -> String {
        let name = format(Date.FormatStyle().month(.wide), date)
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    public static func year(_ date: Date) -> String { format(Date.FormatStyle().year(), date) }

    /// « Jeudi 3 décembre 2026 », for VoiceOver and the day sheet.
    public static func fullDay(_ date: Date) -> String { fullDayWithoutYear(date) + " " + format(Date.FormatStyle().year(), date) }

    /// « Aujourd'hui », « Demain », « Hier », « Jeudi 4 déc. ».
    public static func dayLabel(_ date: Date, today: Date) -> String {
        let days = Calendar.utc.dateComponents([.day], from: today, to: date).day ?? 0
        switch days {
        case 0: return "Aujourd'hui"
        case 1: return "Demain"
        case -1: return "Hier"
        default:
            let text = format(Date.FormatStyle(date: .abbreviated, time: .omitted).weekday(.wide), date)
            return text.prefix(1).uppercased() + text.dropFirst()
        }
    }

    private static func format(_ style: Date.FormatStyle, _ date: Date) -> String {
        var style = style.locale(Locale(identifier: "fr_FR"))
        style.timeZone = TimeZone(identifier: "UTC")!
        return date.formatted(style)
    }
}
