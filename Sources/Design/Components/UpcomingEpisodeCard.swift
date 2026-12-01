import SwiftUI

/// One announced episode: the series' backdrop, its name, the episode and the day it airs.
struct UpcomingEpisodeCard: View {
    let episode: UpcomingEpisode
    var today = Date()

    var body: some View {
        LandscapeCard(
            imageURL: episode.series.backgroundURL ?? episode.series.posterURL,
            title: episode.series.name,
            subtitle: "\(UpcomingEpisode.dayLabel(episode.airDate, today: today)) · \(episode.code)"
        )
        .accessibilityLabel("\(episode.series.name), épisode \(episode.episode) de la saison \(episode.season), \(UpcomingEpisode.dayLabel(episode.airDate, today: today))")
    }
}
