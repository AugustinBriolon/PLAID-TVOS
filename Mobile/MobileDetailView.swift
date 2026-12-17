import SwiftUI

/// Touch title page over the Apple TV app's `DetailViewModel`.
struct MobileDetailView: View {
    @State private var model: DetailViewModel
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(ExtensionStore.self) private var extensions
    @Environment(DownloadStore.self) private var downloads
    @Environment(AuthService.self) private var auth
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var sizeClass

    @State private var sourcePicker: MobileSourcePickerTarget?
    @State private var pickedStream: (target: MobileSourcePickerTarget, stream: StreamItem)?
    @State private var downloadTarget: MobileSourcePickerTarget?
    @State private var downloadStream: StreamItem?
    @State private var showsDownloadConfirm = false
    @State private var settled = TransitionGuard()
    @State private var showsSignIn = false
    @State private var showsExtensions = false

    init(item: MediaItem, season: Int? = nil) {
        _model = State(initialValue: DetailViewModel(item: item, season: season))
    }

    private var summary: MediaItem { model.summary }
    private var isInMyList: Bool { library.isInMyList(anyOf: model.idAliases) }
    private var resume: PlaybackProgress? {
        library.resumeEntry(forTitle: model.summary.id, aliases: model.idAliases)
    }
    /// The episode « Lecture » plays: the one to resume, else the one after the last seen. Nil: the first.
    private var nextUp: VideoItem? { resume?.video ?? library.nextUp(in: model.episodes) }
    private var offline: DownloadRecord? {
        downloads.record(forVideoID: resume?.video?.id ?? summary.id)
            ?? downloads.record(forVideoID: summary.id)
    }

    var body: some View {
        page.background(TransitionGuardAnchor(guardian: settled))
            .reportsNoExtensionWall(model.availability)
            .fullScreenCover(isPresented: $showsSignIn) {
                MobileSignInView(dismissTitle: "Fermer") { showsSignIn = false }
            }
            .sheet(isPresented: $showsExtensions) {
                NavigationStack {
                    MobileExtensionSettings()
                        .navigationTitle("Extensions")
                        .toolbar { Button("OK") { showsExtensions = false } }
                }
            }
    }

    private var page: some View {
        // iPhone Duo open or iPad, in landscape: the artwork in one pane, everything else in the other, the fold
        // between them (HIG « Designing for iPhone Duo »). Elsewhere, one scrolling column as before.
        WideSplit {
            header(fillsPane: true).ignoresSafeArea(edges: .top)
        } secondary: {
            // Under the bars, not behind them: this pane starts with buttons, not artwork.
            ScrollView {
                details.padding(.vertical, Theme.Spacing.m)
            }
        } single: {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    header(fillsPane: false)
                    details
                }
                .padding(.bottom, Theme.Spacing.xl)
            }
            .ignoresSafeArea(edges: .top)
        }
        .background(Theme.Palette.canvas)
        .toolbarBackground(.hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { detailOverflowMenu }
        // Progress saved under TMDB's numbering follows the add-ons' (ADR 0048).
        .task(id: model.state == .loaded) { library.adoptRenamedEpisodes(model.detail?.videos ?? []) }
        .task {
            await model.loadIfNeeded(resumeSeason: resume?.video?.season)
            // Opened under the player by « Reprendre la lecture »: the player asks the extensions first.
            await playback.waitUntilIdle()
            guard !Task.isCancelled else { return }
            await model.checkAvailability(
                extensions: extensions.activeURLs,
                targetVideoID: nextUp?.id,
                device: .current,
                audioLanguage: AppPreferences.shared.preferredAudioLanguage
            )
        }
        .sheet(item: $sourcePicker, onDismiss: handleSourcePickerDismiss) { target in
            MobileStreamsView(
                type: summary.type,
                videoID: target.videoID,
                title: target.title,
                initialStreams: model.prefetchedStreams(for: target.videoID),
                // The sheet shows "Télécharger" only on streams from allowed extensions (ADR 0037).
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

    private func header(fillsPane: Bool) -> some View {
        Color.clear
            .frame(maxHeight: fillsPane ? .infinity : 420)
            .frame(height: fillsPane ? nil : 420)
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

    /// Progress, actions, synopsis, episodes, people and similar titles: under the artwork, or in its own pane.
    private var details: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            // The page opens with what the poster already knew; a failed load used to show nothing at all.
            if case .failed(let message) = model.state {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Label(message, systemImage: "wifi.exclamationmark")
                        .font(.footnote)
                        .foregroundStyle(Theme.Palette.textSecondary)
                    Button("Réessayer") { Task { await model.loadIfNeeded(resumeSeason: resume?.video?.season) } }
                        .buttonStyle(.bordered)
                }
                .padding(.horizontal, Theme.Spacing.m)
            }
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
            // A readable column on a wide screen (iPad, iPhone Duo open): the main button and the synopsis stretched
            // across the whole width, with lines of over 100 characters.
            .frame(maxWidth: sizeClass == .regular ? 600 : .infinity, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Spacing.m)
            if !model.seasons.isEmpty { episodes }
            MobilePeopleRow(people: model.people)
            MobileShelf(title: "Titres similaires", items: model.similar)
        }
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: Theme.Spacing.s) {
            if let offline, let url = downloads.localFileURL(for: offline) {
                Button {
                    settled.run { playback.playDownload(
                        item: offline.item,
                        video: offline.video,
                        fileURL: url,
                        episodes: model.detail?.videos ?? [],
                        audioLanguage: offline.preferredAudioLanguage,
                        subtitleLanguage: offline.preferredSubtitleLanguage,
                        subtitleMode: offline.subtitleMode
                    ) }
                } label: {
                    Label("Lire le téléchargement", systemImage: "arrow.down.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.Palette.match)
                .foregroundStyle(.black)
            }
            // One line: the main action and "Ma liste". Everything else lives in the top-right menu.
            HStack(spacing: Theme.Spacing.s) {
                primaryAction
                myListButton
            }

            if let unavailableNote {
                Text(unavailableNote)
                    .font(.footnote)
                    .foregroundStyle(Theme.Palette.textTertiary)
                    // A sentence, not a button title: it wraps instead of being cut in a narrow pane.
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // No extension is a dead end only if nothing says how to get one (ADR 0092).
            if model.availability == .noExtensions {
                Button(auth.isAuthenticated ? "Ajouter une extension" : "Créer un compte ou se connecter",
                       systemImage: auth.isAuthenticated ? "plus" : "person.crop.circle") {
                    if auth.isAuthenticated { showsExtensions = true } else { showsSignIn = true }
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .controlSize(.large)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    /// Everything that is not the main action or "Ma liste": one menu instead of a row of buttons. iOS 27: the system
    /// overflow menu, which iPhone Duo places on the vertical bar with the other items (HIG); before, a round « … »
    /// button beside the title.
    @ToolbarContentBuilder
    private var detailOverflowMenu: some ToolbarContent {
        if #available(iOS 27.0, *) {
            ToolbarOverflowMenu { overflowActions }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Menu { overflowActions } label: {
                    Label("Plus d’actions", systemImage: "ellipsis")
                        .labelStyle(.iconOnly)
                }
                // Round like « Ma liste » beside it.
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .tint(Theme.Palette.textPrimary)
                .foregroundStyle(Theme.Palette.textPrimary)
            }
        }
    }

    @ViewBuilder
    private var overflowActions: some View {
        if model.availability.offersPlayback {
            if let trailerURL {
                Button("Bande-annonce", systemImage: "play.rectangle") { openURL(trailerURL) }
            }
            Button(sourcesButtonTitle, systemImage: "list.bullet") {
                openSources(video: nextUp, title: summary.name)
            }
            if summary.type == .movie, extensions.offersDownloads {
                Button("Télécharger", systemImage: "arrow.down.circle") {
                    openSources(video: nextUp, title: summary.name)
                }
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
        // Feeds "Pourrait vous plaire": a liked title brings its neighbours, a disliked one is never suggested.
        Section { FeedbackButtons(item: summary, aliases: model.idAliases) }
    }

    private var trailerURL: URL? {
        model.trailerKey.flatMap { URL(string: "https://www.youtube.com/watch?v=\($0)") }
    }

    /// Why nothing offers to play, once the source check came back empty.
    private var unavailableNote: String? {
        switch model.availability {
        case .noExtensions: auth.isAuthenticated
            ? "Aucune extension active : ajoutez l’adresse d’une extension à votre compte pour lire ce titre."
            : "Plaid lit les titres depuis vos propres extensions, liées à votre compte. Créez-en un pour en ajouter."
        // The extension's own message (a provider refusing, a missing setting) says more than « aucune source ».
        case .unavailable(let notices, _): notices.first.map { "Aucune source lisible : \($0)" } ?? "Aucune source disponible pour ce titre."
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

    @ViewBuilder
    private var primaryAction: some View {
        if model.availability.offersPlayback {
            Button {
                settled.run { Task { await playback.play(item: summary, video: nextUp, episodes: model.detail?.videos) } }
            } label: {
                Label(library.playButtonTitle(resume: resume, nextUp: nextUp), systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.Palette.textPrimary)
            .foregroundStyle(Theme.Palette.canvas)
            .disabled(playback.isResolving)
        } else if let trailerURL {
            // No source found: the trailer takes the primary place.
            Button { settled.run { openURL(trailerURL) } } label: {
                Label("Bande-annonce", systemImage: "play.rectangle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.Palette.textPrimary)
            .foregroundStyle(Theme.Palette.canvas)
        }
    }

    /// A round icon beside the main action; with no main action it takes the line and shows its title.
    private var myListButton: some View {
        let standsAlone = !model.availability.offersPlayback && trailerURL == nil
        return Button {
            // The symbol replace only morphs inside an animation transaction (plan 008).
            settled.run {
                withAnimation(.snappy(duration: 0.25, extraBounce: 0)) {
                    library.toggleMyList(summary, aliases: model.idAliases)
                }
            }
        } label: {
            Label("Ma liste", systemImage: isInMyList ? "checkmark" : "plus")
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, value: isInMyList)
                .labelStyle(standsAlone ? AnyLabelStyle(.titleAndIcon) : AnyLabelStyle(.iconOnly))
                .frame(maxWidth: standsAlone ? .infinity : nil)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(standsAlone ? .capsule : .circle)
        .tint(Theme.Palette.textPrimary)
        .foregroundStyle(Theme.Palette.textPrimary)
        .sensoryFeedback(trigger: isInMyList) { _, added in added ? .success : .impact(weight: .light) }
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
                        settled.run { Task { await playback.play(item: summary, video: episode, episodes: model.episodes) } }
                    } label: {
                        MobileEpisodeRow(
                            episode: episode,
                            progress: library.progress(for: episode.id),
                            isWatched: library.isWatched(episode.id),
                            blursImage: AppPreferences.shared.hidesSpoiler(progress: library.progress(for: episode.id))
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
                        if extensions.offersDownloads {
                            Button("Télécharger", systemImage: "arrow.down.circle") {
                                openSources(video: episode, title: "\(summary.name) · \(episode.code)")
                            }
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

/// The check over the picture of a watched episode or film, in the episode list and the calendar.
struct WatchedMark: View {
    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.title3)
            .foregroundStyle(.white)
            .shadow(radius: 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .accessibilityLabel("Vu")
    }
}

private struct MobileEpisodeRow: View {
    let episode: VideoItem
    var progress: PlaybackProgress?
    var isWatched = false
    var blursImage = false

    private var title: String {
        let number = (episode.number ?? episode.episode).map { "\($0). " } ?? ""
        return number + (episode.name ?? "Épisode")
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            ZStack(alignment: .bottom) {
                RemoteImage(url: episode.thumbnail.flatMap(URL.init(string:)), maxPixel: 400, placeholderSymbol: "tv")
                    .frame(width: 128, height: 72)
                    .blur(radius: blursImage ? 6 : 0, opaque: true)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
                if let progress, !progress.isFinished, progress.position > 0 {
                    MobileProgressTrack(fraction: progress.fraction)
                        .padding(4)
                } else if isWatched {
                    WatchedMark()
                }
            }
            .frame(width: 128, height: 72)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.Palette.textPrimary)
                if let overview = episode.overview, !overview.isEmpty, !blursImage {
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

/// Lets one expression pick between two label styles.
private struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView

    init<S: LabelStyle>(_ style: S) {
        make = { configuration in AnyView(Label(configuration).labelStyle(style)) }
    }

    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
