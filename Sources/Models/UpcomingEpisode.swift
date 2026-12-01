import Foundation

/// The next episode of a followed series, with its air date (Stremio's calendar, as one agenda).
public struct UpcomingEpisode: Identifiable, Hashable, Sendable {
    public let series: MediaItem
    public let season: Int
    public let episode: Int
    public let name: String?
    /// Day it airs, at midnight UTC as TMDB gives it.
    public let airDate: Date

    public var id: String { "\(series.id):\(season):\(episode)" }
    public var code: String { "S\(season)E\(episode)" }
    /// The episode's title, unless it is TMDB's placeholder (« Épisode 6 »), which only repeats the number.
    public var displayName: String? {
        guard let name, !name.isEmpty, name.range(of: #"^(épisode|episode)\s*\d+$"#, options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        return name
    }

    public init(series: MediaItem, season: Int, episode: Int, name: String?, airDate: Date) {
        self.series = series
        self.season = season
        self.episode = episode
        self.name = name
        self.airDate = airDate
    }

    /// From today on, soonest first, within `days`.
    public static func agenda(_ episodes: [UpcomingEpisode], from today: Date, days: Int = 30) -> [UpcomingEpisode] {
        let start = Calendar.utc.startOfDay(for: today)
        guard let end = Calendar.utc.date(byAdding: .day, value: days, to: start) else { return [] }
        return episodes.filter { $0.airDate >= start && $0.airDate < end }.sorted { ($0.airDate, $0.series.name) < ($1.airDate, $1.series.name) }
    }

    /// One calendar day and what airs on it.
    public struct Day: Identifiable, Hashable, Sendable {
        public let date: Date
        public let episodes: [UpcomingEpisode]
        public var id: Date { date }
    }

    /// The agenda grouped by day, in order; days without an episode are not listed.
    public static func days(_ episodes: [UpcomingEpisode]) -> [Day] {
        Dictionary(grouping: episodes, by: \.airDate).map { Day(date: $0.key, episodes: $0.value.sorted { $0.series.name < $1.series.name }) }
            .sorted { $0.date < $1.date }
    }

    /// The cells of a month grid starting on Monday: `nil` pads the first row, then one entry per day.
    public static func monthCells(containing date: Date) -> [Date?] {
        let calendar = Calendar.utc
        guard let month = calendar.dateInterval(of: .month, for: date),
              let count = calendar.range(of: .day, in: .month, for: date)?.count else { return [] }
        // Gregorian weekday 1 is Sunday: shift so that Monday is column 0.
        let weekday = (calendar.component(.weekday, from: month.start) + 5) % 7
        return Array(repeating: nil, count: weekday) + (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: month.start) }
    }

    /// « décembre 2026 ».
    public static func monthTitle(_ date: Date) -> String {
        var style = Date.FormatStyle().month(.wide).year().locale(Locale(identifier: "fr_FR"))
        style.timeZone = TimeZone(identifier: "UTC")!
        return date.formatted(style)
    }

    /// « Aujourd'hui », « Demain », « Jeudi 4 déc. ».
    public static func dayLabel(_ date: Date, today: Date) -> String {
        let calendar = Calendar.utc
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: today), to: calendar.startOfDay(for: date)).day ?? 0
        if days == 0 { return "Aujourd'hui" }
        if days == 1 { return "Demain" }
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted).weekday(.wide).locale(Locale(identifier: "fr_FR"))
        style.timeZone = TimeZone(identifier: "UTC")!
        let text = date.formatted(style)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// TMDB's « 2026-12-04 ».
    public static func parseDay(_ text: String?) -> Date? {
        guard let text else { return nil }
        var strategy = Date.ISO8601FormatStyle().year().month().day()
        strategy.timeZone = TimeZone(identifier: "UTC")!
        return try? Date(text, strategy: strategy)
    }
}

extension Calendar {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
}
