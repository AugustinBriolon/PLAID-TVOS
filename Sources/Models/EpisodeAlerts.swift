import Foundation

/// One local notification: what it says, when it goes off on the viewer's own clock, and the title a tap opens.
public struct Reminder: Equatable, Sendable {
    /// Stable for what it announces, so planning again replaces the reminder instead of adding a second one.
    public let id: String
    public let title: String
    public let body: String
    /// Year, month, day and hour, read in the viewer's time zone by the system.
    public let fireDate: DateComponents
    public let titleID: String
    public let titleName: String
    public let mediaType: MediaType
    /// The season a series page opens on.
    public let season: Int?
}

/// Plans the « new episode » reminders of the followed series (ADR 0075): pure, so the tests cover it without the
/// notification centre. TMDB gives days, not hours: every reminder goes off at `hour` on the episode's day.
public enum EpisodeAlerts {
    /// iOS keeps 64 pending local notifications per app: 52 for episodes, 8 for Plaid's events (ADR 0076), 4 spare.
    public static let limit = 52
    public static let hour = 9
    public static let idPrefix = "episode-alert:"

    public static func plan(_ entries: [CalendarEntry], now: Date, calendar: Calendar = .current,
                            hour: Int = hour, limit: Int = limit) -> [Reminder] {
        let episodes = entries.filter(\.isEpisode)
        let byDay = Dictionary(grouping: episodes) { "\($0.title.id)|\($0.date.timeIntervalSince1970)" }
        let alerts = byDay.values.compactMap { group -> (Date, Reminder)? in
            let sorted = group.sorted { ($0.code ?? "") < ($1.code ?? "") }
            guard let first = sorted.first else { return nil }
            var parts = Calendar.utc.dateComponents([.year, .month, .day], from: first.date)
            parts.hour = hour
            guard let fire = calendar.date(from: parts), fire > now else { return nil }
            return (fire, alert(for: sorted, at: parts))
        }
        return alerts.sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }.prefix(limit).map(\.1)
    }

    /// « S38E11 · Titre est disponible aujourd'hui », or « 2 nouveaux épisodes aujourd'hui » for a series' double bill.
    private static func alert(for episodes: [CalendarEntry], at parts: DateComponents) -> Reminder {
        let first = episodes[0]
        let body = episodes.count == 1
            ? "\(first.detail) est disponible aujourd’hui."
            : "\(episodes.count) nouveaux épisodes aujourd’hui (\(episodes.compactMap(\.code).joined(separator: ", ")))."
        let season: Int = if case .episode(let season, _, _) = first.kind { season } else { 1 }
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return Reminder(id: "\(idPrefix)\(first.title.id):\(day)", title: first.title.name, body: body, fireDate: parts,
                        titleID: first.title.id, titleName: first.title.name, mediaType: .series, season: season)
    }
}
