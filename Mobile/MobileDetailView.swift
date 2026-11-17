import SwiftUI

/// Touch title page over the Apple TV app's `DetailViewModel`. Playback comes with the player slice.
struct MobileDetailView: View {
    @State private var model: DetailViewModel

    init(item: MediaItem) {
        _model = State(initialValue: DetailViewModel(item: item))
    }

    private var summary: MediaItem { model.summary }

    private var metaLine: String {
        [summary.releaseInfo, summary.runtime, summary.imdbRating.map { "★ \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                RemoteImage(url: model.backdropURL, maxPixel: 1600, showsPlaceholder: false)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipped()
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text(summary.name).font(.title.weight(.bold))
                    if !metaLine.isEmpty {
                        Text(metaLine).font(.subheadline).foregroundStyle(Theme.Palette.textSecondary)
                    }
                    if let genres = summary.genres, !genres.isEmpty {
                        Text(genres.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.Palette.textTertiary)
                    }
                    if let description = summary.description {
                        Text(description).font(.body).foregroundStyle(Theme.Palette.textSecondary)
                    }
                    if let director = model.directorLine {
                        Text(director).font(.footnote).foregroundStyle(Theme.Palette.textTertiary)
                    }
                    if let cast = model.castLine {
                        Text(cast).font(.footnote).foregroundStyle(Theme.Palette.textTertiary)
                    }
                }
                .foregroundStyle(Theme.Palette.textPrimary)
                .padding(.horizontal, Theme.Spacing.m)
                MobileShelf(title: "Titres similaires", items: model.similar)
            }
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.Palette.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadIfNeeded(resumeSeason: nil) }
    }
}
