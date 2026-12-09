import SwiftUI

/// One announced episode: the series' backdrop, its name, the day it airs and the episode.
struct UpcomingEpisodeCard: View {
    let entry: CalendarEntry
    var today = ReleaseCalendar.day(of: Date())

    var body: some View {
        LandscapeCard(
            imageURL: entry.title.backgroundURL ?? entry.title.posterURL,
            title: entry.title.name,
            subtitle: "\(ReleaseCalendar.dayLabel(entry.date, today: today)) · \(entry.code ?? "")"
        )
        .accessibilityLabel("\(entry.title.name), \(entry.detail), \(ReleaseCalendar.dayLabel(entry.date, today: today))")
    }
}
