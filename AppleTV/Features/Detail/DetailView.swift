import SwiftUI

/// Title page: hero, actions, seasons/episodes and similar titles.
struct DetailView: View {
    @State private var model: DetailViewModel
    @State private var sourcePicker: SourcePickerTarget?
    @State private var pickedStream: (target: SourcePickerTarget, stream: StreamItem)?
    @State private var preferences = AppPreferences.shared
    @Environment(ExtensionStore.self) private var extensions
    @Environment(AuthService.self) private var auth
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @State private var showsYouTubeHint = false
    @State private var showsAddExtension = false
    @FocusState private var focused: String?
    @State private var playOrigin: String?
    /// Turns true on first appearance; coming back from a pushed page does not replay the entrance.
    @State private var heroShown = false

    /// The episode the page opens on (reached from the calendar): its season is selected, its card scrolled to and focused.
    private let focusEpisode: Int?
    @State private var didFocusEpisode = false

    init(item: MediaItem, season: Int? = nil, episode: Int? = nil) {
        _model = State(initialValue: DetailViewModel(item: item, season: season))
        focusEpisode = episode
    }

    /// The card of `focusEpisode` in the season on show.
    private var targetEpisodeID: String? {
        focusEpisode.flatMap { number in model.episodesInSelectedSeason.first { $0.episodeNumber == number }?.id }
    }

    private var resume: PlaybackProgress? {
        library.resumeEntry(forTitle: model.summary.id, aliases: model.idAliases)
    }

    /// The episode « Lecture » plays: the one to resume, else the one after the last seen. Nil: the first.
    private var nextUp: VideoItem? { resume?.video ?? library.nextUp(in: model.episodes) }

    /// What « Choisir une source » in « Plus » picks for: the film, or the series' episode to resume (else its first).
    private var sourcePickerTarget: SourcePickerTarget? {
        guard model.item.type == .series else {
            return SourcePickerTarget(video: nil, videoID: model.summary.id, title: model.summary.name)
        }
        guard let episode = nextUp ?? model.detail?.videos?.firstEpisode else { return nil }
        return SourcePickerTarget(video: episode, videoID: episode.id, title: "\(model.summary.name) · \(episode.code)")
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                hero
                switch model.state {
                case .failed(let message):
                    StateView(kind: .error(message) { Task { await model.loadIfNeeded(resumeSeason: resume?.video?.season) } })
                        .frame(height: 400)
                        .transition(.opacity)
                case .loaded:
                    VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                        if !model.distinctions.isEmpty { awardsSection }
                        if model.item.type == .series { episodesSection }
                        if !model.people.isEmpty {
                            ShelfRow("Réalisation et distribution", items: model.people) { member in
                                NavigationLink(value: member) {
                                    CastCard(member: member)
                                }
                                .buttonStyle(PlainFocusStyle())
                            }
                        }
                        if !model.similar.isEmpty {
                            ShelfRow("Titres similaires", items: model.similar) { item in
                                NavigationLink(value: item) { PosterCard(item: item) }
                                    .buttonStyle(CardFocusStyle())
                            }
                        }
                    }
                    .transition(.opacity)
                case .idle, .loading:
                    ShelfSkeleton(cardSize: model.item.type == .series ? Theme.Card.episodeSize : Theme.Card.posterSize)
                        .transition(.opacity)
                }
            }
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .animation(Theme.Motion.fade, value: model.state)
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .background(Theme.Palette.canvas)
        .navigationDestination(for: CastMember.self) { member in
            PersonDetailView(member: member)
        }
        .task { await model.loadIfNeeded(resumeSeason: resume?.video?.season) }
        #if DEBUG
        // `-plaidDebugSources worst|few|one` opens the source picker over test sources.
        .onChange(of: model.state == .loaded) { _, loaded in
            if loaded, SourceFixtures.requested != nil {
                sourcePicker = SourcePickerTarget(video: nil, videoID: model.summary.id, title: model.summary.name)
            }
        }
        #endif
        #if DEBUG
        // Store-screenshot automation: `-plaidDebugHideSpoilers YES` turns the spoiler blur on.
        .onAppear { if UserDefaults.standard.bool(forKey: "plaidDebugHideSpoilers") { preferences.hideSpoilers = true } }
        #endif
        // Progress saved under TMDB's numbering follows the add-ons' (ADR 0048).
        .task(id: model.state == .loaded) { library.adoptRenamedEpisodes(model.detail?.videos ?? []) }
        // Opened on an episode: the row scrolls to its card, then the focus follows (the card is lazy: retried).
        .task(id: model.state == .loaded) {
            guard model.state == .loaded, !didFocusEpisode, let id = targetEpisodeID else { return }
            didFocusEpisode = true
            for delay in [250, 300, 400, 500] {
                try? await Task.sleep(for: .milliseconds(delay))
                focused = "episode-\(id)"
                try? await Task.sleep(for: .milliseconds(60))
                if focused == "episode-\(id)" { break }
            }
        }
        .task(id: "\(model.state == .loaded)-\(extensions.activeURLs.joined(separator: ","))") {
            guard model.state == .loaded else { return }
            // Opened under the player by « Reprendre la lecture »: the player asks the extensions first.
            await playback.waitUntilIdle()
            guard !Task.isCancelled else { return }
            await model.checkAvailability(extensions: extensions.activeURLs, targetVideoID: nextUp?.id, device: .current,
                                          audioLanguage: preferences.preferredAudioLanguage)
        }
        .restoresFocusAfterPlayback($focused, to: playOrigin)
        .alert("Bande-annonce", isPresented: $showsYouTubeHint) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Installez l’app YouTube depuis l’App Store pour voir la bande-annonce.")
        }
        .reportsNoExtensionWall(model.availability)
        .fullScreenCover(isPresented: $showsAddExtension) { AddExtensionSheet() }
        .fullScreenCover(item: $sourcePicker, onDismiss: playPickedStream) { target in
            StreamsView(
                type: model.item.type,
                videoID: target.videoID,
                title: debugSourceTitle ?? target.title,
                backdropURL: model.backdropURL,
                initialStreams: debugSourceStreams ?? model.prefetchedStreams(for: target.videoID)
            ) { stream in
                pickedStream = (target, stream)
            }
        }
    }

    // MARK: Hero

    /// Hero = décision de lecture : identité, méta, pitch court, reprise, CTA, statut sources.
    private var hero: some View {
        let item = model.summary
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Spacer(minLength: 0)
            LogoTitle(name: item.name, logoURL: item.logoURL)
                .stagedEntrance(0, shown: heroShown, reduceMotion: reduceMotion)
            MetaLine(rating: item.displayRating, components: item.metaComponents)
                .stagedEntrance(1, shown: heroShown, reduceMotion: reduceMotion)
            if let description = item.description, !description.isEmpty {
                Text(description)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(2)
                    .frame(maxWidth: Theme.Layout.synopsisWidth, alignment: .leading)
                    .stagedEntrance(1, shown: heroShown, reduceMotion: reduceMotion)
            }
            if let resume, resume.position > 0 {
                HStack(spacing: Theme.Spacing.m) {
                    ProgressBar(fraction: resume.fraction).frame(width: 300)
                    if let remaining = resume.remainingLabel {
                        Text(remaining).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
            }
            if preferences.showWatchProviders,
               let providers = model.detail?.watchProviders,
               !providers.isEmpty {
                watchProvidersSection(providers)
            }
            actions
                .stagedEntrance(2, shown: heroShown, reduceMotion: reduceMotion)
            availabilityNotice
        }
        .onAppear { heroShown = true }
        .padding(.horizontal, Theme.Spacing.gutter)
        .padding(.bottom, Theme.Spacing.l)
        .frame(maxWidth: .infinity, minHeight: Theme.Layout.billboardHeight, alignment: .bottomLeading)
        // Fixed height + pinned backdrop URL: avoid layout jump when secondary metadata arrives below.
        .background(alignment: .top) {
            BakedBackdrop(url: model.backdropURL, dimming: 0.3)
                .frame(height: Theme.Layout.backdropHeight)
                .ignoresSafeArea()
        }
        .focusSection()
    }

    /// Façade SVOD : tuiles verre sombre alignées BrandHub (pas de pastilles blanches).
    private func watchProvidersSection(_ providers: [WatchProvider]) -> some View {
        let shown = Array(providers.prefix(4))
        let tile: CGFloat = 44
        let radius: CGFloat = 11
        return HStack(alignment: .center, spacing: Theme.Spacing.m) {
            Text("Disponible sur")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textTertiary)
            HStack(spacing: Theme.Spacing.s) {
                ForEach(shown) { provider in
                    ZStack {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(Color(white: 0.12).opacity(0.9))
                        RemoteImage(url: provider.logoURL, maxPixel: 80, showsPlaceholder: false, contentMode: .fit)
                            .padding(7)
                    }
                    .frame(width: tile, height: tile)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                    }
                    .accessibilityLabel(provider.name)
                }
                if providers.count > shown.count {
                    Text("+\(providers.count - shown.count)")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.textTertiary)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var actions: some View {
        HStack(spacing: Theme.Spacing.m) {
            // No source found: the trailer takes the primary place and nothing offers to play.
            if model.availability.offersPlayback {
                Button(library.playButtonTitle(resume: resume, nextUp: nextUp), systemImage: "play.fill") {
                    playOrigin = "play"
                    Task { await playback.play(item: model.summary, video: nextUp, episodes: model.detail?.videos) }
                }
                .buttonStyle(PillButtonStyle(kind: .primary))
                .focused($focused, equals: "play")
            }

            // No extension: the way to get one is the main action, not a sentence (ADR 0092).
            if model.availability == .noExtensions {
                Button(auth.isAuthenticated ? "Ajouter une extension" : "Connecter un compte",
                       systemImage: auth.isAuthenticated ? "plus" : "person.crop.circle") {
                    showsAddExtension = true
                }
                .buttonStyle(PillButtonStyle(kind: .primary))
            } else if let trailerURL = model.trailerURL, !model.availability.offersPlayback {
                trailerButton(trailerURL, kind: .primary)
            }

            MyListButton(isInMyList: library.isInMyList(anyOf: model.idAliases)) {
                library.toggleMyList(model.summary, aliases: model.idAliases)
            }

            // Three buttons at most: the main action, "Ma liste", and one menu for the rest.
            Menu {
                if model.availability.offersPlayback || model.availability == .noExtensions {
                    if let trailerURL = model.trailerURL {
                        Button("Bande-annonce", systemImage: "play.rectangle") { openTrailer(trailerURL) }
                    }
                }
                if model.availability.offersPlayback {
                    // A series picks for the episode « Lecture » would play: changing its language was otherwise
                    // only reachable with a long press on the episode card.
                    if let target = sourcePickerTarget {
                        Button("Choisir une source", systemImage: "list.bullet") { sourcePicker = target }
                    }
                }
                // Feeds "Pourrait vous plaire": a liked title brings its neighbours, a disliked one is never suggested.
                Section { FeedbackButtons(item: model.summary, aliases: model.idAliases) }
            } label: {
                Label("Plus", systemImage: "ellipsis")
            }
            .buttonStyle(PillButtonStyle())
        }
        .padding(.top, Theme.Spacing.s)
        .animation(reduceMotion ? nil : Theme.Motion.fade, value: model.availability.offersPlayback)
    }

    private func trailerButton(_ url: URL, kind: PillButtonStyle.Kind = .secondary) -> some View {
        Button("Bande-annonce", systemImage: "play.rectangle") { openTrailer(url) }
            .buttonStyle(PillButtonStyle(kind: kind))
    }

    private func openTrailer(_ url: URL) {
        openURL(url) { accepted in
            if !accepted { showsYouTubeHint = true }
        }
    }

    private var availabilityDotColor: Color {
        switch model.availability {
        case .idle, .checking: Theme.Palette.textTertiary
        case .available: Theme.Palette.match
        case .unavailable, .noExtensions: Theme.Palette.danger
        }
    }

    private var availabilityLabel: String {
        switch model.availability {
        case .idle, .checking:
            "Vérification des sources…"
        case .available(let playableCount, _):
            "\(playableCount) source\(playableCount > 1 ? "s" : "") disponible\(playableCount > 1 ? "s" : "")"
        case .unavailable(let notices, let totalCount):
            unavailableSummary(notices: notices, totalCount: totalCount)
        case .noExtensions:
            auth.isAuthenticated ? "Aucune extension sur votre compte pour lire ce titre" : "Plaid lit depuis vos extensions, liées à un compte"
        }
    }

    private var availabilityNotice: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Circle()
                .fill(availabilityDotColor)
                .overlay {
                    Circle()
                        .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                }
                .frame(width: 10, height: 10)
            Text(availabilityLabel)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .animation(reduceMotion ? nil : Theme.Motion.fade, value: model.availability)
    }

    private func unavailableSummary(notices: [String], totalCount: Int) -> String {
        if let first = notices.first {
            return "Aucune source lisible — \(first)"
        }
        if totalCount > 0 {
            return "Aucune source compatible (\(totalCount) filtrée\(totalCount > 1 ? "s" : ""))"
        }
        return "Aucune source disponible"
    }

    // MARK: Distinctions

    private var awardsSection: some View {
        ShelfRow("Distinctions", items: model.distinctions) { distinction in
            AwardDistinctionCard(distinction: distinction)
        }
    }

    // MARK: Episodes

    private var episodesSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if model.seasons.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Spacing.s) {
                        ForEach(model.seasons, id: \.self) { season in
                            Button(DetailViewModel.seasonLabel(season)) { model.selectedSeason = season }
                                .buttonStyle(ChipButtonStyle(isSelected: model.selectedSeason == season))
                        }
                    }
                    .padding(.leading, Theme.Spacing.gutter)
                    .padding(.trailing, Theme.Spacing.gutter + 90)
                    .padding(.vertical, Theme.Spacing.m)
                }
                .scrollIndicators(.hidden)
                .padding(.trailing, -90)
                .horizontalEdgeFade()
                .focusSection()
            }
            ShelfRow("Épisodes", items: model.episodesInSelectedSeason) { episode in
                episodeCard(episode)
            }
            .scrolled(to: targetEpisodeID)
        }
    }

    private func episodeCard(_ episode: VideoItem) -> some View {
        let progress = library.progress(for: episode.id)
        let watched = progress?.isFinished == true
        // The focused card grows 8 pt downwards: the overview must sit clear of it.
        return VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Button {
                playOrigin = "episode-\(episode.id)"
                Task { await playback.play(item: model.summary, video: episode, episodes: model.episodes) }
            } label: {
                LandscapeCard(
                    imageURL: episode.thumbnailURL ?? model.summary.backgroundURL,
                    title: "\(episode.episodeNumber). \(episode.cleanName ?? "Épisode \(episode.episodeNumber)")",
                    subtitle: watched ? "Vu" : nil,
                    progress: watched ? nil : progress.map(\.fraction),
                    size: Theme.Card.episodeSize,
                    blursImage: preferences.hidesSpoiler(progress: progress)
                )
                .overlay(alignment: .topTrailing) {
                    if watched { WatchedBadge() }
                }
            }
            .buttonStyle(CardFocusStyle())
            .focused($focused, equals: "episode-\(episode.id)")
            .contextMenu {
                Button("Choisir une source", systemImage: "list.bullet") {
                    sourcePicker = SourcePickerTarget(video: episode, videoID: episode.id, title: "\(model.summary.name) · \(episode.code)")
                }
            }
            // The synopsis spoils as much as the picture.
            if let overview = episode.overview, !overview.isEmpty, !preferences.hidesSpoiler(progress: progress) {
                Text(overview)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textTertiary)
                    .lineLimit(2)
                    .frame(width: Theme.Card.episodeSize.width, alignment: .leading)
            }
        }
    }

    private var debugSourceTitle: String? {
        #if DEBUG
        SourceFixtures.requested == "long" ? SourceFixtures.longTitle : nil
        #else
        nil
        #endif
    }

    private var debugSourceStreams: [StreamItem]? {
        #if DEBUG
        SourceFixtures.requested.map(SourceFixtures.streams)
        #else
        nil
        #endif
    }

    private func playPickedStream() {
        guard let picked = pickedStream else { return }
        pickedStream = nil
        Task {
            await playback.play(item: model.summary, video: picked.target.video, episodes: model.detail?.videos, preferred: picked.stream)
        }
    }
}

struct SourcePickerTarget: Identifiable {
    let video: VideoItem?
    let videoID: String
    let title: String
    var id: String { videoID }
}

private struct AwardDistinctionCard: View {
    let distinction: AwardDistinction
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @State private var showsYouTubeHint = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.xs) {
                Circle()
                    .fill(distinction.won ? Theme.Palette.rating : Theme.Palette.surfaceRaised)
                    .frame(width: Theme.Layout.glyphDisc, height: Theme.Layout.glyphDisc)
                    .overlay {
                        Image(systemName: distinction.won ? "trophy.fill" : "sparkles")
                            .font(Theme.Typography.glyph)
                            .foregroundStyle(distinction.won ? Theme.Palette.canvas : Theme.Palette.textPrimary)
                    }

                Text(distinction.won
                     ? "\(distinction.shortCeremonyLabel) \(String(distinction.year))"
                     : "Nominé · \(distinction.shortCeremonyLabel) \(String(distinction.year))")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(isFocused ? Theme.Palette.textPrimary : Theme.Palette.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }

            Text(distinction.category)
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Palette.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(width: 340, height: 100, alignment: .leading)
        .background(isFocused ? Theme.Palette.surfaceRaised : Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Palette.focusRing, lineWidth: isFocused ? 2 : 0)
        }
        .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: false, focusScale: 1.04, reduceMotion: reduceMotion))
        .animation(Theme.Motion.focus, value: isFocused)
        .focusable()
        .focused($isFocused)
    }
}

/// A series opened on one of its episodes: from the release calendar or « Prochains épisodes ».
struct EpisodeRoute: Hashable {
    let item: MediaItem
    let season: Int
    let episode: Int
}
