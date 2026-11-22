import SwiftUI

/// Touch title page over the Apple TV app's `DetailViewModel`.
struct MobileDetailView: View {
    @State private var model: DetailViewModel
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(ExtensionStore.self) private var extensions
    @Environment(DownloadStore.self) private var downloads
    @Environment(\.openURL) private var openURL

    @State private var sourcePicker: MobileSourcePickerTarget?
    @State private var pickedStream: (target: MobileSourcePickerTarget, stream: StreamItem)?
    @State private var downloadTarget: MobileSourcePickerTarget?
    @State private var downloadStream: StreamItem?
    @State private var showsDownloadConfirm = false

    init(item: MediaItem) {
        _model = State(initialValue: DetailViewModel(item: item))
    }

    private var summary: MediaItem { model.summary }
    private var isInMyList: Bool { library.isInMyList(anyOf: model.idAliases) }
    private var resume: PlaybackProgress? {
        library.resumeEntry(forTitle: model.summary.id, aliases: model.idAliases)
    }
    private var offline: DownloadRecord? {
        downloads.record(forVideoID: resume?.video?.id ?? summary.id)
            ?? downloads.record(forVideoID: summary.id)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                header
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    if let resume, resume.position > 0 {
                        HStack(spacing: Theme.Spacing.s) {
                            MobileProgressTrack(fraction: resume.fraction)
                            if let remaining = resume.remainingLabel {
                                Text(remaining)
                                    .font(.caption)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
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
        .toolbar { detailOverflowMenu }
        .task {
            await model.loadIfNeeded(resumeSeason: resume?.video?.season)
            await model.checkAvailability(
                extensions: extensions.activeURLs,
                targetVideoID: resume?.video?.id,
                device: .current
            )
        }
        .sheet(item: $sourcePicker, onDismiss: handleSourcePickerDismiss) { target in
            MobileStreamsView(
                type: summary.type,
                videoID: target.videoID,
                title: target.title,
                initialStreams: model.prefetchedStreams(for: target.videoID),
                onDownload: { stream in
                    downloadTarget = target
                    downloadStream = stream
                    sourcePicker = nil
                },
                onSelect: { stream in
                    pickedStream = (target, stream)
                }
            )
        }
        .sheet(isPresented: $showsDownloadConfirm, onDismiss: {
            downloadStream = nil
            downloadTarget = nil
        }) {
            if let stream = downloadStream {
                MobileDownloadConfirmView(
                    item: summary,
                    video: downloadTarget?.video,
                    stream: stream
                ) {
                    showsDownloadConfirm = false
                }
            }
        }
    }

    // MARK: - Header

    private var header: some View {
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
                    LogoTitle(
                        name: summary.name,
                        logoURL: summary.logoURL,
                        maxSize: CGSize(width: 280, height: 96),
                        font: .largeTitle.weight(.black)
                    )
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
            if let offline, let url = downloads.localFileURL(for: offline) {
                Button {
                    playback.playDownload(
                        item: offline.item,
                        video: offline.video,
                        fileURL: url,
                        episodes: model.detail?.videos ?? [],
                        audioLanguage: offline.preferredAudioLanguage,
                        subtitleLanguage: offline.preferredSubtitleLanguage,
                        subtitleMode: offline.subtitleMode
                    )
                } label: {
                    Label("Lire le téléchargement", systemImage: "arrow.down.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.Palette.match)
                .foregroundStyle(.black)
            }
            if model.availability.offersPlayback {
                Button {
                    Task {
                        await playback.play(item: summary, video: resume?.video, episodes: model.detail?.videos)
                    }
                } label: {
                    Label(resume?.resumeButtonTitle ?? "Lecture", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.Palette.textPrimary)
                .foregroundStyle(Theme.Palette.canvas)
                .disabled(playback.isResolving)
            } else if let trailerURL {
                // No source found: the trailer takes the primary place.
                Button { openURL(trailerURL) } label: {
                    Label("Bande-annonce", systemImage: "play.rectangle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.Palette.textPrimary)
                .foregroundStyle(Theme.Palette.canvas)
            }

            // Movies: sources + download live in the top-right overflow menu.
            if summary.type == .series, model.availability.offersPlayback {
                Button {
                    openSources(video: resume?.video, title: summary.name)
                } label: {
                    Label(sourcesButtonTitle, systemImage: "list.bullet")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Theme.Palette.textPrimary)
            }

            secondaryActions

            if let unavailableNote {
                Text(unavailableNote)
                    .font(.footnote)
                    .foregroundStyle(Theme.Palette.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .controlSize(.large)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    @ToolbarContentBuilder
    private var detailOverflowMenu: some ToolbarContent {
        if summary.type == .movie, model.availability.offersPlayback || offline != nil {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if model.availability.offersPlayback {
                        Button(sourcesButtonTitle, systemImage: "list.bullet") {
                            openSources(video: resume?.video, title: summary.name)
                        }
                        Button("Télécharger", systemImage: "arrow.down.circle") {
                            openSources(video: resume?.video, title: summary.name)
                        }
                    }
                    if let offline, let url = downloads.localFileURL(for: offline) {
                        Button("Lire le téléchargement", systemImage: "arrow.down.circle.fill") {
                            playback.playDownload(
                                item: offline.item,
                                video: offline.video,
                                fileURL: url,
                                episodes: model.detail?.videos ?? [],
                                audioLanguage: offline.preferredAudioLanguage,
                                subtitleLanguage: offline.preferredSubtitleLanguage,
                                subtitleMode: offline.subtitleMode
                            )
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Actions")
            }
        }
    }

    private var trailerURL: URL? {
        model.trailerKey.flatMap { URL(string: "https://www.youtube.com/watch?v=\($0)") }
    }

    /// Why nothing offers to play, once the source check came back empty.
    private var unavailableNote: String? {
        switch model.availability {
        case .noExtensions: "Aucune extension active : ajoutez-en depuis votre espace compte pour lire ce titre."
        case .unavailable: "Aucune source disponible pour ce titre."
        case .idle, .checking, .available: nil
        }
    }

    private var sourcesButtonTitle: String {
        switch model.availability {
        case .available(let playable, _): "Choisir une source (\(playable))"
        case .checking: "Recherche de sources…"
        default: "Choisir une source"
        }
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
            if let url = trailerURL, model.availability.offersPlayback {
                Button { openURL(url) } label: {
                    Label("Bande-annonce", systemImage: "play.rectangle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Theme.Palette.textPrimary)
            }
            // Feeds "Pourrait vous plaire": a liked title brings its neighbours, a disliked one is never suggested.
            FeedbackButtons(item: summary, aliases: model.idAliases)
                .buttonStyle(.bordered)
                .tint(Theme.Palette.textPrimary)
        }
        // Icons only: four labelled buttons do not fit a phone's width and their titles were cut.
        // The titles stay as accessibility labels.
        .labelStyle(.iconOnly)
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
                HStack(alignment: .center, spacing: Theme.Spacing.s) {
                    Button {
                        Task { await playback.play(item: summary, video: episode, episodes: model.episodes) }
                    } label: {
                        MobileEpisodeRow(
                            episode: episode,
                            progress: library.progress(for: episode.id),
                            isWatched: library.isWatched(episode.id)
                        )
                    }
                    .buttonStyle(.plain)
                    Menu {
                        Button("Lecture", systemImage: "play.fill") {
                            Task { await playback.play(item: summary, video: episode, episodes: model.episodes) }
                        }
                        Button("Choisir une source", systemImage: "list.bullet") {
                            openSources(video: episode, title: "\(summary.name) · \(episode.code)")
                        }
                        Button("Télécharger", systemImage: "arrow.down.circle") {
                            openSources(video: episode, title: "\(summary.name) · \(episode.code)")
                        }
                        if let offline = downloads.record(forVideoID: episode.id),
                           let url = downloads.localFileURL(for: offline) {
                            Button("Lire le téléchargement", systemImage: "arrow.down.circle.fill") {
                                playback.playDownload(
                                    item: offline.item,
                                    video: offline.video,
                                    fileURL: url,
                                    episodes: model.episodes,
                                    audioLanguage: offline.preferredAudioLanguage,
                                    subtitleLanguage: offline.preferredSubtitleLanguage,
                                    subtitleMode: offline.subtitleMode
                                )
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.title3)
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
    }

    private func openSources(video: VideoItem?, title: String) {
        let videoID = video?.id ?? summary.id
        sourcePicker = MobileSourcePickerTarget(videoID: videoID, title: title, video: video)
    }

    private func handleSourcePickerDismiss() {
        if let picked = pickedStream {
            pickedStream = nil
            Task {
                await playback.play(
                    item: summary,
                    video: picked.target.video,
                    episodes: model.detail?.videos,
                    preferred: picked.stream
                )
            }
            return
        }
        if downloadStream != nil {
            Task { @MainActor in
                await Task.yield()
                showsDownloadConfirm = true
            }
        }
    }
}

struct MobileSourcePickerTarget: Identifiable {
    let videoID: String
    let title: String
    var video: VideoItem?
    var id: String { videoID }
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
    var progress: PlaybackProgress?
    var isWatched = false

    private var title: String {
        let number = (episode.number ?? episode.episode).map { "\($0). " } ?? ""
        return number + (episode.name ?? "Épisode")
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            ZStack(alignment: .bottom) {
                RemoteImage(url: episode.thumbnail.flatMap(URL.init(string:)), maxPixel: 400, placeholderSymbol: "tv")
                    .frame(width: 128, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
                if let progress, !progress.isFinished, progress.position > 0 {
                    MobileProgressTrack(fraction: progress.fraction)
                        .padding(4)
                } else if isWatched {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .shadow(radius: 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                }
            }
            .frame(width: 128, height: 72)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.Palette.textPrimary)
                if let overview = episode.overview, !overview.isEmpty {
                    Text(overview).font(.caption).foregroundStyle(Theme.Palette.textTertiary).lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct MobilePeopleRow: View {
    let people: [CastMember]
    private static let portraitSize: CGFloat = 76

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
                            // Opens the actor's or director's page, zooming out of the portrait.
                            PersonLink(member: person, context: "people", diameter: Self.portraitSize) {
                                RemoteImage(url: person.photoURL, maxPixel: 300, placeholderSymbol: "person.fill")
                                    .frame(width: Self.portraitSize, height: Self.portraitSize)
                                    .clipShape(Circle())
                            } caption: {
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
