import SwiftUI

/// Touch title page over the Apple TV app's `DetailViewModel`.
struct MobileDetailView: View {
    @State private var model: DetailViewModel
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(\.openURL) private var openURL

    init(item: MediaItem) {
        _model = State(initialValue: DetailViewModel(item: item))
    }

    private var summary: MediaItem { model.summary }
    private var isInMyList: Bool { library.isInMyList(anyOf: model.idAliases) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                header
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    actions
                    if let description = summary.description, !description.isEmpty {
                        Text(description).font(.callout).foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
                if !model.seasons.isEmpty { episodes }
                MobilePeopleRow(people: model.people)
                MobileShelf(title: "Titres similaires", items: model.similar)
            }
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.Palette.canvas)
        .ignoresSafeArea(edges: .top)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadIfNeeded(resumeSeason: nil) }
    }

    // MARK: - Header

    private var header: some View {
        // The image sits in an overlay: a filling 16:9 backdrop must not widen the page beyond the screen.
        Color.clear
            .frame(height: 420)
            .overlay { RemoteImage(url: model.backdropURL ?? summary.posterURL, maxPixel: 1600, showsPlaceholder: false) }
            .clipped()
            .overlay {
                LinearGradient(
                    stops: [.init(color: .clear, location: 0.35), .init(color: Theme.Palette.canvas, location: 1)],
                    startPoint: .top, endPoint: .bottom
                )
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(summary.name)
                        .font(.largeTitle.weight(.black))
                        .foregroundStyle(Theme.Palette.textPrimary)
                    MobileMetaLine(item: summary)
                    if let genres = summary.genres, !genres.isEmpty {
                        Text(genres.prefix(3).joined(separator: " · "))
                            .font(.footnote)
                            .foregroundStyle(Theme.Palette.textTertiary)
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
            }
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: Theme.Spacing.s) {
            Button {
                Task { await playback.play(item: summary, episodes: model.detail?.videos) }
            } label: {
                Label("Lecture", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.Palette.textPrimary)
            .foregroundStyle(Theme.Palette.canvas)
            .disabled(playback.isResolving)
            secondaryActions
        }
        .controlSize(.large)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private var secondaryActions: some View {
        HStack(spacing: Theme.Spacing.s) {
            Button {
                library.toggleMyList(summary, aliases: model.idAliases)
            } label: {
                Label("Ma liste", systemImage: isInMyList ? "checkmark" : "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.Palette.surfaceRaised)
            if let key = model.trailerKey, let url = URL(string: "https://www.youtube.com/watch?v=\(key)") {
                Button { openURL(url) } label: {
                    Label("Bande-annonce", systemImage: "play.rectangle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Theme.Palette.textPrimary)
            }
        }
        .foregroundStyle(Theme.Palette.textPrimary)
    }

    // MARK: - Episodes

    private var episodes: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Picker("Saison", selection: $model.selectedSeason) {
                ForEach(model.seasons, id: \.self) { season in
                    Text(DetailViewModel.seasonLabel(season)).tag(Optional(season))
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.Palette.textPrimary)
            ForEach(model.episodesInSelectedSeason) { episode in
                Button {
                    Task { await playback.play(item: summary, video: episode, episodes: model.episodes) }
                } label: {
                    MobileEpisodeRow(episode: episode)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
    }
}

/// Year, runtime and rating on one line.
private struct MobileMetaLine: View {
    let item: MediaItem

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            if let year = item.releaseInfo { Text(year) }
            if let runtime = item.runtime { Text(runtime) }
            if let rating = item.imdbRating {
                Label(rating, systemImage: "star.fill").foregroundStyle(Theme.Palette.rating)
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Theme.Palette.textSecondary)
        .labelStyle(.titleAndIcon)
    }
}

private struct MobileEpisodeRow: View {
    let episode: VideoItem

    private var title: String {
        let number = (episode.number ?? episode.episode).map { "\($0). " } ?? ""
        return number + (episode.name ?? "Épisode")
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            RemoteImage(url: episode.thumbnail.flatMap(URL.init(string:)), maxPixel: 400, placeholderSymbol: "tv")
                .frame(width: 128, height: 72)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.Palette.textPrimary)
                if let overview = episode.overview, !overview.isEmpty {
                    Text(overview).font(.caption).foregroundStyle(Theme.Palette.textTertiary).lineLimit(3)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MobilePeopleRow: View {
    let people: [CastMember]

    var body: some View {
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Réalisation et distribution")
                    .font(.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .padding(.horizontal, Theme.Spacing.m)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: Theme.Spacing.s) {
                        ForEach(people) { person in
                            VStack(spacing: Theme.Spacing.xxs) {
                                RemoteImage(url: person.photoURL, maxPixel: 300, placeholderSymbol: "person.fill")
                                    .frame(width: 76, height: 76)
                                    .clipShape(Circle())
                                Text(person.name).font(.caption.weight(.semibold)).foregroundStyle(Theme.Palette.textPrimary)
                                if let character = person.character {
                                    Text(character).font(.caption2).foregroundStyle(Theme.Palette.textTertiary)
                                }
                            }
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .frame(width: 88)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.m)
                }
            }
        }
    }
}
