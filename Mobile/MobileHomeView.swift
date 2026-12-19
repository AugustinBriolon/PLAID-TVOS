import SwiftUI

/// Touch home: the Apple TV app's rows (`HomeViewModel`), sized for a phone or a tablet.
struct MobileHomeView: View {
    @State private var model: HomeViewModel
    @State private var forYou = ForYouViewModel()
    @State private var showsSettings = false
    @State private var showsSignIn = false
    @State private var showsProfiles = false
    @Environment(AuthService.self) private var auth
    @Environment(ProfileStore.self) private var profiles
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openTitle) private var openTitle
    @Environment(MobilePlayerHost.self) private var player: MobilePlayerHost?

    init(scope: MediaType?) {
        _model = State(initialValue: HomeViewModel(scope: scope, snapshots: .standard))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if let billboard = model.billboard {
                    PosterLink(item: billboard, context: "billboard") { MobileBillboard(item: billboard) }
                } else if isLoading {
                    MobileBillboardSkeleton()
                }
                MobileContinueShelf(entries: library.continueWatching(type: model.scope)) { entry in
                    guard !playback.isResolving else { return }
                    // Under the player: closing it lands on the title, not on the home (ADR 0099). Once the player covers
                    // the screen, so it grows out of the card alone.
                    // Closed, the page zooms back into the card the film came out of.
                    let open: () -> Void = { openTitle?(entry.item, from: entry.cardSourceID) }
                    if let player { player.openUnderPlayer(open) } else { open() }
                    Task { await playback.play(item: entry.item, video: entry.video) }
                } onRemove: { entry in
                    library.removeFromContinueWatching(titleID: entry.item.id)
                }
                // The rows wait for the catalog: shown one by one, the Top 10 and the billboard pushed the rest down.
                if isLoading {
                    ForEach(0..<3, id: \.self) { _ in MobileShelfSkeleton() }
                } else {
                    discoveryRows
                    ForEach(model.shelves) { MobileShelf(title: $0.title, items: $0.items) }
                }
            }
            .animation(Theme.Motion.fade, value: isLoading)
            .padding(.bottom, Theme.Spacing.xl)
            .frame(maxWidth: sizeClass == .regular ? 1100 : .infinity)
            .frame(maxWidth: .infinity)
        }
        .overlay {
            if model.state.isFailure {
                MobileLoadOverlay(state: model.state) { Task { await model.retry() } }
            }
        }
        .modifier(HomeFailureRecovery(model: model))
        // Back from the background (network settings, another app): a failed home loads again by itself.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.retry() } }
        }
        .animation(Theme.Motion.fade, value: forYou.items)
        // What was watched, liked or disliked changed, or another profile took over: rank again.
        .task(id: library.tasteSignature) {
            await forYou.refresh(progress: library.allProgress, feedback: library.feedbackEntries, scope: model.scope)
        }
        .ignoresSafeArea(edges: .top)
        .sheet(isPresented: $showsSettings) { MobileSettingsView() }
        .fullScreenCover(isPresented: $showsSignIn) {
            MobileSignInView(dismissTitle: "Fermer") { showsSignIn = false }
        }
        .fullScreenCover(isPresented: $showsProfiles) {
            MobileProfilesView { showsProfiles = false }
        }
        // A real toolbar button: an overlay above the billboard link let taps fall through to the poster.
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if auth.isAuthenticated {
                    Button {
                        showsProfiles = true
                    } label: {
                        // A title with the picture: iPhone Duo shows it in overflow menus and expanded bars (HIG).
                        Label {
                            Text("Profils")
                        } icon: {
                            ProfileAvatarView(avatar: profiles.active.avatar, size: 28)
                        }
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(auth.isAuthenticated ? "Réglages" : "Se connecter", systemImage: auth.isAuthenticated ? AppTab.settings.symbol : AppTab.profiles.symbol) {
                    if auth.isAuthenticated { showsSettings = true } else { showsSignIn = true }
                }
            }
        }
        .task { await model.loadIfNeeded() }
    }
}

extension MobileHomeView {
    private var isLoading: Bool { model.state == .idle || model.state == .loading }
    private var top10: some View { MobileTop10Shelf(title: model.top10Title, items: model.top10) }
    private var forYouRow: some View { MobileShelf(title: ForYouViewModel.title, items: forYou.items, offersFeedback: true) }
    private var nowPlaying: some View { MobileShelf(title: "Actuellement au cinéma", items: model.nowPlaying) }
    private var sagas: some View { MobileSagaShelf(title: "Sagas & Franchises", sagas: model.sagas) }
    private var awardedMovies: some View { MobileAwardedShelf(title: "Films primés", entries: model.awardedMovies) }
    private var awardedSeries: some View { MobileAwardedShelf(title: "Séries primées", entries: model.awardedSeries) }

    /// The Apple TV home's rows, in its order for each tab (`HomeView`).
    @ViewBuilder
    private var discoveryRows: some View {
        switch model.scope {
        case .movie:
            nowPlaying
            forYouRow
            MobileHubShelf(title: "Plateformes de streaming", hubs: model.moviePlatforms)
            top10
            sagas
            MobileHubShelf(title: "Studios de cinéma", hubs: model.movieStudios)
            awardedMovies
        case .series:
            MobileHubShelf(title: "Plateformes de streaming", hubs: model.seriesPlatforms)
            top10
            MobileHubShelf(title: "Studios & Chaînes de prestige", hubs: model.seriesNetworks)
            awardedSeries
            forYouRow
        case nil:
            top10
            MobileHubShelf(title: "Plateformes de streaming", hubs: model.moviePlatforms)
            nowPlaying
            forYouRow
            sagas
            awardedMovies
            awardedSeries
        }
    }
}

private struct MobileBillboard: View {
    let item: MediaItem
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// A short screen in landscape (iPhone, iPhone Duo closed): the 520 pt poster filled it and cut the logo off.
    static func height(regular: Bool, short: Bool) -> CGFloat { short ? 280 : regular ? 420 : 520 }

    /// The picture's bottom fading into the page, so the rows below sit apart from it.
    static func fade(regular: Bool) -> some View {
        LinearGradient(colors: [.clear, Theme.Palette.canvas], startPoint: .top, endPoint: .bottom)
            .frame(height: regular ? 200 : 140)
    }

    var body: some View {
        // Phone in portrait: upright poster. Wider screens (iPad, landscape): wide backdrop, so the first view shows
        // the rows below it too.
        let short = verticalSizeClass == .compact
        let height = Self.height(regular: sizeClass == .regular, short: short)
        let wide = sizeClass == .regular || short
        let url = wide ? (item.backgroundURL ?? item.posterURL) : (item.posterURL ?? item.backgroundURL)
        Color.clear
            .frame(height: height)
            .overlay { RemoteImage(url: url, maxPixel: 1600) }
            .clipped()
            // Full width, apart from the logo: tied to the logo's 640 pt, it stopped in the middle of the picture on a
            // wide screen (iPad in landscape, iPhone Duo open).
            .overlay(alignment: .bottom) { Self.fade(regular: sizeClass == .regular) }
            .overlay(alignment: .bottomLeading) {
                LogoTitle(
                    name: item.name,
                    logoURL: item.logoURL,
                    maxSize: sizeClass == .regular ? CGSize(width: 420, height: 140) : CGSize(width: 280, height: 96),
                    font: .largeTitle.weight(.black)
                )
                .padding(Theme.Spacing.m)
                .frame(maxWidth: sizeClass == .regular ? 640 : .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(item.name)
    }
}

extension PlaybackProgress {
    /// The picture of its « Reprendre la lecture » card, which the player grows out of.
    var artworkURL: URL? { video?.thumbnailURL ?? item.backgroundURL ?? item.posterURL }
    /// Its card's id for `matchedTransitionSource`: the title page opened under the player closes into the card.
    var cardSourceID: String { "continue|\(item.id)" }
}

/// Horizontal « Reprendre la lecture »: same data as the Apple TV row, synced via `LibraryStore`.
struct MobileContinueShelf: View {
    let entries: [PlaybackProgress]
    let onPlay: (PlaybackProgress) -> Void
    var onRemove: ((PlaybackProgress) -> Void)?
    @Environment(\.openTitle) private var openTitle
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Reprendre la lecture")
                    .font(.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .padding(.horizontal, Theme.Spacing.m)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: Theme.Spacing.s) {
                        ForEach(entries) { entry in
                            ContinueCardButton(entry: entry, wide: sizeClass == .regular) { onPlay(entry) }
                            .contextMenu {
                                Button("Voir la fiche", systemImage: "info.circle") { openTitle?(entry.item) }
                                Button("Retirer", systemImage: "xmark.circle", role: .destructive) {
                                    onRemove?(entry)
                                }
                                // The app's white tint painted the icon white beside red text: the system colours both.
                                .tint(nil)
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.m)
                }
            }
        }
    }
}

/// Marks a view the title pages zoom back into, when the stack has a namespace for them.
private struct TransitionSource: ViewModifier {
    let id: String
    @Environment(\.posterNamespace) private var posters

    func body(content: Content) -> some View {
        if let posters { content.matchedTransitionSource(id: id, in: posters) } else { content }
    }
}

/// A continue-watching card that tells the player where it is, so the player grows out of it.
private struct ContinueCardButton: View {
    let entry: PlaybackProgress
    let wide: Bool
    let play: () -> Void
    @Environment(MobilePlayerHost.self) private var player: MobilePlayerHost?
    /// Not state: the frame changes with every scrolled point and nothing on screen is drawn from it.
    @State private var frame = Frame()

    var body: some View {
        Button {
            player?.noteLaunch(PlayerLaunch(frame: frame.rect, artwork: entry.artworkURL))
            play()
        } label: {
            MobileContinueCard(entry: entry, wide: wide)
        }
        .buttonStyle(.plain)
        .modifier(TransitionSource(id: entry.cardSourceID))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame.rect = $0 }
    }

    private final class Frame {
        var rect = CGRect.zero
    }
}

private struct MobileContinueCard: View {
    let entry: PlaybackProgress
    var wide = false

    private var width: CGFloat { wide ? 280 : 220 }
    private var height: CGFloat { wide ? 158 : 124 }

    var body: some View {
        RemoteImage(url: entry.artworkURL, maxPixel: 800)
        .frame(width: width, height: height)
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(entry.item.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let video = entry.video {
                    Text("\(video.code) · \(video.cleanName ?? "")")
                        .font(.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(1)
                }
                MobileProgressTrack(fraction: entry.fraction)
                    .padding(.top, Theme.Spacing.xxs)
            }
            .foregroundStyle(Theme.Palette.textPrimary)
            .padding(Theme.Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(entry.item.name)
    }
}

/// Compact red progress track shared by continue-watching cards and the title page.
struct MobileProgressTrack: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Palette.track)
                Capsule().fill(Theme.Palette.accent)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
        .accessibilityLabel("Progression \(Int(fraction * 100)) %")
    }
}

struct MobileShelf: View {
    let title: String
    let items: [MediaItem]
    /// Long press on a poster offers "J'aime" / "Je n'aime pas" (the recommendations row).
    var offersFeedback = false

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .padding(.horizontal, Theme.Spacing.m)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: Theme.Spacing.s) {
                        ForEach(items) { item in
                            PosterLink(item: item, context: title) { MobilePoster(item: item) }
                                .contextMenu { if offersFeedback { FeedbackButtons(item: item) } }
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.m)
                }
            }
        }
    }
}

struct MobilePoster: View {
    let item: MediaItem
    @Environment(\.horizontalSizeClass) private var sizeClass

    static func size(regular: Bool) -> CGSize { regular ? CGSize(width: 152, height: 228) : CGSize(width: 112, height: 168) }

    var body: some View {
        let size = Self.size(regular: sizeClass == .regular)
        RemoteImage(url: item.posterURL, maxPixel: Theme.Card.posterPixel)
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
            .seenPosterFade(item, badgeSize: 18)
            .accessibilityLabel(item.name)
    }
}

/// The billboard's place while the catalog loads: same height and fade, so nothing below it moves when it arrives.
private struct MobileBillboardSkeleton: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        Theme.Palette.surface
            .frame(height: MobileBillboard.height(regular: sizeClass == .regular, short: verticalSizeClass == .compact))
            // The real picture's fade: a hard edge left no room between the block and the first row.
            .overlay(alignment: .bottom) { MobileBillboard.fade(regular: sizeClass == .regular) }
            .accessibilityElement()
            .accessibilityLabel("Chargement du catalogue")
    }
}

/// A `MobileShelf` still loading: same title line, poster size and insets.
private struct MobileShelfSkeleton: View {
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let poster = MobilePoster.size(regular: sizeClass == .regular)
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            // The headline's line height, so the row is as tall as the real one.
            Text("Chargement").font(.headline).hidden()
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: Theme.Radius.badge).fill(Theme.Palette.surface).frame(width: 160)
                }
                .padding(.horizontal, Theme.Spacing.m)
            HStack(spacing: Theme.Spacing.s) {
                ForEach(0..<8, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: Theme.Radius.badge).fill(Theme.Palette.surface)
                        .frame(width: poster.width, height: poster.height)
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

/// Spinner while the first load runs, the error text if it failed (with « Réessayer » when the screen can load again).
struct MobileLoadOverlay: View {
    let state: LoadState
    var retry: (() -> Void)?

    var body: some View {
        switch state {
        case .idle, .loading: ProgressView()
        case .failed(let message):
            ContentUnavailableView {
                Label("Chargement impossible", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                if let retry { Button("Réessayer", action: retry).buttonStyle(.borderedProminent) }
            }
        case .loaded: EmptyView()
        }
    }
}
