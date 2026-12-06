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

/// Plans the automatic reminders of the followed titles (ADR 0075): new episodes of series and release days of films,
/// minus the titles the viewer muted one by one. Pure, so the tests cover it without the notification centre. TMDB
/// gives days, not hours: every reminder goes off at `hour` on the day.
public enum EpisodeAlerts {
    /// iOS keeps 64 pending local notifications per app: 52 for episodes, 8 for Plaid's events (ADR 0076), 4 spare.
    public static let limit = 52
    public static let hour = 9
    public static let idPrefix = "episode-alert:"

    public static func plan(_ entries: [CalendarEntry], now: Date, series: Bool = true, movies: Bool = false,
                            muted: Set<String> = [], calendar: Calendar = .current,
                            hour: Int = hour, limit: Int = limit) -> [Reminder] {
        let wanted = entries.filter { ($0.isEpisode ? series : movies) && !muted.contains($0.title.id) }
        let byDay = Dictionary(grouping: wanted) { "\($0.title.id)|\($0.date.timeIntervalSince1970)" }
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

    /// « S38E11 · Titre est disponible aujourd'hui », « 2 nouveaux épisodes aujourd'hui » for a series' double bill,
    /// « Le film sort aujourd'hui. » for a film.
    private static func alert(for episodes: [CalendarEntry], at parts: DateComponents) -> Reminder {
        let first = episodes[0]
        let day = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        guard first.isEpisode else {
            return Reminder(id: "\(idPrefix)\(first.title.id):\(day)", title: first.title.name, body: "Le film sort aujourd’hui.",
                            fireDate: parts, titleID: first.title.id, titleName: first.title.name, mediaType: .movie, season: nil)
        }
        let body = episodes.count == 1
            ? "\(first.detail) est disponible aujourd’hui."
            : "\(episodes.count) nouveaux épisodes aujourd’hui (\(episodes.compactMap(\.code).joined(separator: ", ")))."
        let season: Int = if case .episode(let season, _, _) = first.kind { season } else { 1 }
        return Reminder(id: "\(idPrefix)\(first.title.id):\(day)", title: first.title.name, body: body, fireDate: parts,
                        titleID: first.title.id, titleName: first.title.name, mediaType: .series, season: season)
    }
}
