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
