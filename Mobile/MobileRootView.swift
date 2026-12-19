import SwiftUI

/// Bottom tab bar: the Apple TV rail's browsing destinations (`AppTab`), each with its own navigation stack.
struct MobileRootView: View {
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(AuthService.self) private var auth
    @Environment(ProfileStore.self) private var profiles
    @Environment(LibraryStore.self) private var library
    @Environment(ExtensionStore.self) private var extensions
    @Environment(CloudSyncEngine.self) private var syncEngine

    @State private var showsProfiles = false
    @State private var selectedTab: AppTab = .home
    /// Raised each time the Recherche tab is chosen: the search field takes focus and the keyboard opens.
    @State private var searchRequest = 0
    /// The film open on this iPhone, which outlives the player's screen while it is reduced during a cast.
    @State private var player = MobilePlayerHost()

    /// The film the bar stands for, from « Lecture » to the player's close, with no gap: between the source found and
    /// the player loading it, a bar that went and came back was a new one, and the first reduction lost it.
    private var barTitle: String? {
        guard playback.session != nil || playback.isResolving || player.controller != nil,
              !player.holdsBar, !player.isLeaving else { return nil }
        return player.controller?.session?.item.name ?? playback.session?.item.name ?? playback.resolvingItem?.name ?? ""
    }

    /// A film is asked for or open, and not reduced.
    private var wantsPlayer: Bool { (playback.session != nil || playback.isResolving) && !player.isMinimized && !player.isLeaving }

    /// Choosing Recherche raises the search request, so the keyboard opens (a re-tap too, where the platform sends it).
    private var tabSelection: Binding<AppTab> {
        Binding(
            get: { selectedTab },
            set: { newValue in
                if newValue == .search { searchRequest += 1 }
                selectedTab = newValue
            }
        )
    }

    #if DEBUG
    /// `documents:name.mp4`: a file copied into the app's Documents folder (`devicectl device copy to`).
    private static func debugLink(_ link: String) -> String {
        guard link.hasPrefix("documents:"),
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return link }
        return documents.appendingPathComponent(String(link.dropFirst("documents:".count))).absoluteString
    }
    #endif

    var body: some View {
        @Bindable var playback = playback
        TabView(selection: tabSelection) {
            tab(.home) { MobileHomeView(scope: nil) }
            tab(.movies) { MobileHomeView(scope: .movie) }
            tab(.series) { MobileHomeView(scope: .series) }
            tab(.myList) { MobileMyListView() }
            tab(.search) { MobileSearchView(focusRequest: searchRequest) }
        }
        .modifier(NowPlayingPresentation(player: player, filmTitle: barTitle, wantsPlayer: wantsPlayer))
        // Here rather than in the player's screen: the next episode loads while the player is reduced too.
        .task(id: playback.session?.id) {
            // Once the player stands still: libVLC sets up its picture on the main thread when the film starts, and the
            // opening froze for 600 ms (`scripts/perf/motion.py`, 2026-12-19). At most the opening's 0.42 s later.
            await player.untilStill()
            if let session = playback.session { player.load(session, playback: playback) }
        }
        // A film that failed or ended by itself; one closed by the viewer, or replaced by another, ends in `onClose`,
        // before its session goes, so its position is saved under its own title.
        .onChange(of: playback.session == nil && !playback.isResolving) { _, closed in
            if closed { player.end() }
        }
        .onAppear {
            playback.onClose = { player.end() }
            playback.confirmReplacing = { await player.confirmReplacing(with: $0) }
        }
        .modifier(ReplacementQuestion(player: player))
        // A card that starts a film says where it is: the player grows out of it (`ContinueCardButton`).
        .environment(player)
        // Back on this iPhone from a TV (« Lire sur », or the TV lost): the picture is here again, so is the player.
        // Not between two episodes, when AirPlay video stops for a moment.
        .onChange(of: player.controller?.engine.playsElsewhere) { wasElsewhere, elsewhere in
            if wasElsewhere == true, elsewhere != true, player.controller?.isAdvancing != true { player.isMinimized = false }
        }
        // First launch, signed out: the sign-in page, which "Plus tard" dismisses for good (as on the Apple TV).
        .fullScreenCover(isPresented: Binding(get: { auth.showsWelcome }, set: { if !$0 { syncEngine.continueWithoutAccount() } })) {
            MobileSignInView(dismissTitle: "Plus tard") { syncEngine.continueWithoutAccount() }
        }
        .fullScreenCover(isPresented: $showsProfiles) {
            MobileProfilesView {
                showsProfiles = false
            }
        }
        #if DEBUG
        .onAppear {
            // `PLAID_DEBUG_CALENDAR`: skip the sign-in page, so the calendar can be reached on a fresh simulator.
            if ProcessInfo.processInfo.environment["PLAID_DEBUG_CALENDAR"] != nil { auth.dismissWelcome() }
            AirPlayVideoDebug.runIfAsked()
            if let link = ProcessInfo.processInfo.environment["PLAID_DEBUG_ANY_SOURCE"] {
                playback.answerEveryLookup(with: Self.debugLink(link))
            }
            // `PLAID_DEBUG_PLAY_EPISODES` (`PLAID_DEBUG_START_AT`): the test series, like `-plaidDebugPlayEpisodes`.
            if let link = ProcessInfo.processInfo.environment["PLAID_DEBUG_PLAY_EPISODES"] {
                auth.dismissWelcome()
                let startAt = Double(ProcessInfo.processInfo.environment["PLAID_DEBUG_START_AT"] ?? "") ?? 0
                Task { await playback.playTestSeries(link: link, startAt: startAt) }
                return
            }
            // A bare link played at launch (`PLAID_DEBUG_PLAY_URL`), like `-plaidDebugPlayURL` on the Apple TV.
            guard let asked = ProcessInfo.processInfo.environment["PLAID_DEBUG_PLAY_URL"] else { return }
            let link = Self.debugLink(asked)
            auth.dismissWelcome()
            let item = MediaItem(id: PlaybackCoordinator.testLinkItemID, name: "Film de test", type: .movie)
            Task { await playback.play(item: item, preferred: StreamItem(name: "Test", url: link)) }
            // `PLAID_DEBUG_PLAY_SECOND=25,45`: another film asked to play at those seconds, as a « Lecture » tapped
            // on a page while the first one is reduced (`MiniPlayerTests`).
            for delay in (ProcessInfo.processInfo.environment["PLAID_DEBUG_PLAY_SECOND"] ?? "").split(separator: ",").compactMap({ Double($0) }) {
                Task {
                    try? await Task.sleep(for: .seconds(delay))
                    let other = MediaItem(id: "debug:other", name: "Autre film", type: .movie)
                    await playback.play(item: other, preferred: StreamItem(name: "Test", url: link))
                }
            }
        }
        #endif
        #if DEBUG
        .modifier(DebugCalendar())
        #endif
        // A tapped reminder opens its title from Ma liste.
        .modifier(RemindersRefresh { selectedTab = .myList })
        .alert("Profil supprimé", isPresented: Binding(
            get: { !profiles.removedElsewhere.isEmpty },
            set: { if !$0 { profiles.removedElsewhere = [] } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(ProfileStore.removedElsewhereMessage(profiles.removedElsewhere))
        }
        .alert("Appareil déconnecté", isPresented: Binding(
            get: { !auth.devicesSignedOutBySignIn.isEmpty },
            set: { if !$0 { auth.devicesSignedOutBySignIn = [] } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(AuthService.signedOutByThisSignIn(auth.devicesSignedOutBySignIn))
        }
        .alert("Lecture impossible", isPresented: Binding(
            get: { playback.errorMessage != nil },
            set: { if !$0 { playback.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
            if playback.canRetry {
                Button("Réessayer") { Task { await playback.retryLastPlay() } }
            }
        } message: {
            Text(playback.errorMessage ?? "")
        }
        // Each profile has its own list and progress: follow the active one.
        // A Letterboxd diary linked to this profile is read again when it may have changed (ADR 0047).
        .task(id: profiles.activeID) {
            await EpisodeNumbering.migrateProgress(library: library, service: MediaService())
            await LetterboxdSync.refreshIfDue(profileID: profiles.activeID, library: library)
        }
        .onChange(of: profiles.activeID) { _, id in
            // A film reduced to the bar belongs to the profile that started it: its position is saved there first.
            playback.close()
            library.switchProfile(to: id)
            extensions.switchProfile(to: id)
            syncEngine.triggerPushDebounced()
        }
        .onChange(of: profiles.profiles) {
            syncEngine.triggerPushDebounced()
        }
        .onChange(of: library.syncRevision) {
            // While a title plays this fires every 10 s with the saved position: sent once a minute (ADR 0063).
            syncEngine.triggerPushDebounced(duringPlayback: playback.session != nil)
        }
        // The last position goes out as soon as playback ends, not at the next minute.
        .onChange(of: playback.session == nil) { _, ended in
            if ended { syncEngine.triggerPushDebounced() }
        }
        .onChange(of: auth.isAuthenticated) { _, signedIn in
            if !signedIn { playback.close() }
        }
        // The account's profiles replaced this device's first-launch profile, or sign-in asked who is watching.
        .onChange(of: profiles.adoptionCount) {
            showsProfiles = true
        }
    }

    private func tab(_ destination: AppTab, @ViewBuilder content: @escaping () -> some View) -> some TabContent<AppTab> {
        Tab(destination.title, systemImage: destination.symbol, value: destination) {
            MobileStack(content: content)
                .safeAreaInset(edge: .bottom) { nowPlayingCapsule }
        }
    }

    /// Before iOS 26.1, without the tab bar's accessory slot: the bar on a capsule of its own above the tabs.
    @ViewBuilder private var nowPlayingCapsule: some View {
        if #unavailable(iOS 26.1) {
            if let barTitle {
                MobileMiniPlayer(controller: player.controller, resolvingTitle: barTitle) { player.isMinimized = false }
                    .padding(.vertical, Theme.Spacing.xxs)
                    .background(.regularMaterial, in: .capsule)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { player.barFrame = $0 }
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.bottom, Theme.Spacing.xs)
            }
        }
    }
}

/// Asked when a title is started while another plays reduced to its bar (`MobilePlayerHost.confirmReplacing`).
private struct ReplacementQuestion: ViewModifier {
    let player: MobilePlayerHost

    func body(content: Content) -> some View {
        content.alert("Remplacer la lecture en cours ?", isPresented: Binding(
            get: { player.replacement != nil },
            set: { if !$0 { player.answerReplacement(false) } }
        ), presenting: player.replacement) { replacement in
            Button("Lire « \(replacement.next) »") { player.answerReplacement(true) }
            Button("Annuler", role: .cancel) { player.answerReplacement(false) }
        } message: { replacement in
            Text("« \(replacement.playing) » est en cours de lecture et s'arrêtera. Sa position est enregistrée.")
        }
    }
}

/// The player over the tabs, growing out of the bar and shrinking back into it (`ExpandingPlayer`), and the bar itself.
private struct NowPlayingPresentation: ViewModifier {
    @Environment(PlaybackCoordinator.self) private var playback
    let player: MobilePlayerHost
    let filmTitle: String?
    /// A film is asked for or open, and not reduced.
    let wantsPlayer: Bool
    /// The player is over the tabs, from its first frame out of the bar to its last frame into it.
    @State private var showsPlayer = false
    /// 0: at its anchor; 1: the whole screen.
    @State private var expansion: CGFloat = 0
    @State private var anchor = PlayerAnchor.bar

    /// `wantsPlayer` now, not when the task or the animation began: both read it after a moment.
    private var isWanted: Bool { (playback.session != nil || playback.isResolving) && !player.isMinimized && !player.isLeaving }

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(showsPlayer && expansion > 0.99)
            .overlay {
                if showsPlayer {
                    ExpandingPlayer(expansion: $expansion, anchor: anchor, barFrame: player.barFrame, onSwipeDown: swipedDown) {
                        // Closed with the X, the paused film slides off. Ended by itself or failed, it has stopped: its
                        // spinner and close button would slide off with it.
                        if anchor == .below, player.controller == nil {
                            Color.black.ignoresSafeArea()
                        } else {
                            // Out of a card, the buttons come in as the card opens, over its picture.
                            MobilePlayerView(host: player, chromeOpacity: player.poster != nil ? expansion : 1)
                        }
                    }
                }
            }
            .modifier(NowPlayingAccessory(player: player, filmTitle: filmTitle))
            .onChange(of: wantsPlayer) { _, wants in wants ? open() : shrink() }
    }

    /// Out of the tapped card at once, or out of the bar, which comes first: the player a moment later.
    private func open() {
        player.isMoving = true
        Task {
            let launch = player.takeLaunch()
            if launch == nil { try? await Task.sleep(for: .milliseconds(60)) }
            guard isWanted else {
                player.isMoving = false
                return player.playerCovered()
            }
            // Also when a film starts while the last one still slides off: that one's black stand-in goes.
            anchor = launch.map(PlayerAnchor.card) ?? .bar
            player.poster = launch?.artwork
            if !showsPlayer {
                expansion = 0
                showsPlayer = true
                try? await Task.sleep(for: .milliseconds(16))
            }
            // `.removed`: once the last frame is drawn. Logically complete came at 98.6 %, and the page pushed under
            // then held the last frames for up to half a second (`scripts/perf/motion.py`, 2026-12-19).
            withAnimation(ExpandingPlayer<EmptyView>.spring, completionCriteria: .removed) { expansion = 1 } completion: {
                // Open, a swipe down reduces it: it follows the finger toward the bar from now on.
                if isWanted { anchor = .bar }
                player.isMoving = false
                player.playerCovered()
            }
        }
    }

    /// Reduced: the player shrinks into the bar. Closed: it slides down off the page it was over. It leaves the
    /// screen once there.
    private func shrink() {
        anchor = player.isMinimized ? .bar : .below
        player.isMoving = false
        // Closed with the X, or before the player covered the screen: the bar leaves the tab bar and the title page
        // opens under the player first, while it still covers the screen. Done during the slide, they froze its
        // first frames (85 and 147 ms measured).
        let settlesFirst = player.isLeaving || player.opensPageUnderPlayer
        player.playerCovered()
        guard settlesFirst else { return slideOff() }
        Task {
            try? await Task.sleep(for: .milliseconds(1))
            slideOff()
        }
    }

    private func slideOff() {
        withAnimation(ExpandingPlayer<EmptyView>.spring, completionCriteria: .removed) { expansion = 0 } completion: {
            // Off the screen: the film closed with the X stops now, where its stop holds nothing that moves.
            player.finishLeaving()
            if !isWanted { showsPlayer = false }
        }
    }

    /// Reduced into the bar, as a music app's player; closed only before a film is open.
    private func swipedDown() {
        player.controller == nil ? playback.close() : (player.isMinimized = true)
    }
}

/// iOS 26.1 and later: the bar in the tab bar's own accessory slot, in Liquid Glass, folded into the tab bar's row
/// when the page scrolls down, as in the Music app.
private struct NowPlayingAccessory: ViewModifier {
    let player: MobilePlayerHost
    /// The film's title, from « Lecture » on: nil when no film is asked for or open.
    let filmTitle: String?

    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content
                // There under the open player too, as in the Music app: the player grows out of it and shrinks back
                // into it.
                .tabViewBottomAccessory(isEnabled: filmTitle != nil) {
                    NowPlayingBar(player: player, resolvingTitle: filmTitle) { player.isMinimized = false }
                }
                // Folded on scroll only while the bar is there, as in the Music app: the tab bar alone stays put.
                .tabBarMinimizeBehavior(filmTitle != nil ? .onScrollDown : .automatic)
        } else {
            content
        }
    }
}

@available(iOS 26.1, *)
private struct NowPlayingBar: View {
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    let player: MobilePlayerHost
    let resolvingTitle: String?
    let expand: () -> Void

    var body: some View {
        MobileMiniPlayer(controller: player.controller, resolvingTitle: resolvingTitle, isInline: placement == .inline, expand: expand)
            // Where the player grows out of and shrinks back into (`ExpandingPlayer`).
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { player.barFrame = $0 }
    }
}

/// A poster opened from a given place: the source id lets the title page zoom out of that very poster. Nil when no
/// poster on screen stands for it (a menu, a reminder, the player): the page slides in (`ZoomFromSource`).
struct PosterRoute: Hashable {
    let item: MediaItem
    let sourceID: String?
    /// Set by a saga card that stands for one season.
    var season: Int? = nil
}

extension EnvironmentValues {
    @Entry var posterNamespace: Namespace.ID?
}

/// Navigation stack whose title and person pages grow out of the tapped poster or portrait.
/// Opens a title page from code, e.g. a context menu, where no link can be tapped.
struct OpenTitleAction {
    let open: (MediaItem, Int?) -> Void
    /// `season`: the season the title page opens on (an episode chosen in the calendar).
    func callAsFunction(_ item: MediaItem, season: Int? = nil) { open(item, season) }
}

extension EnvironmentValues {
    @Entry var openTitle: OpenTitleAction?
}

struct MobileStack<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Namespace private var posters
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            content()
                .background(Theme.Palette.canvas)
                .navigationDestination(for: PosterRoute.self) { route in
                    MobileDetailView(item: route.item, season: route.season)
                        .modifier(ZoomFromSource(sourceID: route.sourceID, namespace: posters))
                }
                .navigationDestination(for: BrandHub.self) { MobileHubCatalogView(hub: $0) }
                .navigationDestination(for: PeopleSearchRoute.self) { MobilePeopleSearchView(query: $0.query) }
                .navigationDestination(for: StudiosSearchRoute.self) { MobileStudiosSearchView(route: $0) }
                .navigationDestination(for: SagaCollection.self) { MobileSagaView(saga: $0) }
                .navigationDestination(for: PersonRoute.self) { route in
                    MobilePersonView(member: route.member)
                        .modifier(ZoomFromSource(sourceID: route.sourceID, namespace: posters))
                }
        }
        .environment(\.posterNamespace, posters)
        .environment(\.openTitle, OpenTitleAction { item, season in
            path.append(PosterRoute(item: item, sourceID: nil, season: season))
        })
    }
}

/// A page zooms out of its source only when the source is on screen. Zoomed out of nothing, iOS shrank the page
/// under it into a rounded card, with a dark band behind the Dynamic Island (owner's recording, 2026-12-19): a page
/// opened from code slides in instead.
private struct ZoomFromSource: ViewModifier {
    let sourceID: String?
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if let sourceID {
            content.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            content
        }
    }
}

/// A poster that opens its title page. `context` tells apart the same title shown in two rows.
struct PosterLink<Label: View>: View {
    let item: MediaItem
    let context: String
    /// A saga card for one season: its own zoom source (two seasons are two cards) and the season to open.
    var season: Int? = nil
    @ViewBuilder let label: () -> Label
    @Environment(\.posterNamespace) private var posters

    private var sourceID: String { "\(context)|\(item.id)" + (season.map { "|s\($0)" } ?? "") }

    var body: some View {
        NavigationLink(value: PosterRoute(item: item, sourceID: sourceID, season: season)) {
            if let posters {
                label().matchedTransitionSource(id: sourceID, in: posters)
            } else {
                label()
            }
        }
        .buttonStyle(.plain)
    }
}

/// Posters in a grid that adapts from a phone to a tablet.
struct MobilePosterGrid: View {
    let items: [MediaItem]
    let context: String
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var minimum: CGFloat { sizeClass == .regular ? 140 : 104 }

    var body: some View {
        EvenColumnGrid(minimum: minimum) {
            ForEach(items) { item in
                PosterLink(item: item, context: context) {
                    RemoteImage(url: item.posterURL, maxPixel: Theme.Card.posterPixel)
                        .aspectRatio(2 / 3, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
                        .seenPosterFade(item, badgeSize: 18)
                        .accessibilityLabel(item.name)
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
    }
}

struct MobileMyListView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(ProfileStore.self) private var profiles
    @State private var calendar = ReleaseCalendarModel()
    @State private var showsCalendar = false
    @State private var filterText = ""
    @Environment(\.openTitle) private var openTitle

    private var followedTitles: [MediaItem] { library.followedTitles }

    var body: some View {
        // A search shows only the matching titles, without the row of upcoming episodes above them.
        let upcoming = filterText.isEmpty ? calendar.upcoming(today: ReleaseCalendar.day(of: Date())) : []
        ScrollView {
            if !upcoming.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Prochains épisodes").font(.title3.weight(.bold))
                        .padding(.horizontal, Theme.Spacing.m)
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: Theme.Spacing.s) {
                            ForEach(upcoming) { entry in
                                PosterLink(item: entry.title, context: "upcoming") { MobileUpcomingCard(entry: entry) }
                            }
                        }
                        .padding(.horizontal, Theme.Spacing.m)
                    }
                    .scrollIndicators(.hidden)
                }
                .padding(.vertical, Theme.Spacing.s)
            }
            MobilePosterGrid(items: LibraryFilter.matching(library.myList, query: filterText), context: "myList")
        }
        .task(id: followedTitles.map(\.id)) { await calendar.load(items: followedTitles, profileID: profiles.activeID) }
        .onChange(of: ReminderCenter.shared.tapped, initial: true) { _, route in
            guard let route else { return }
            showsCalendar = false
            openTitle?(route.item, season: route.season)
            ReminderCenter.shared.tapped = nil
        }
        .sheet(isPresented: $showsCalendar) {
            MobileReleaseCalendar(entries: calendar.entries, isLoading: calendar.isLoading, missingCount: calendar.missingCount)
        }
        #if DEBUG
        // `PLAID_DEBUG_CALENDAR=1` opens the calendar once the dates are in, for screenshots.
        .onChange(of: calendar.entries.isEmpty) { _, empty in
            if !empty, ProcessInfo.processInfo.environment["PLAID_DEBUG_CALENDAR"] != nil { showsCalendar = true }
        }
        #endif
        .overlay {
            if !filterText.isEmpty, !library.myList.isEmpty, LibraryFilter.matching(library.myList, query: filterText).isEmpty {
                ContentUnavailableView.search(text: filterText)
            } else if library.myList.isEmpty {
                ContentUnavailableView(
                    "Votre liste est vide", systemImage: AppTab.myList.symbol,
                    description: Text("Ajoutez des films et des séries avec le bouton « Ma liste » pour les retrouver ici.")
                )
            }
        }
        .navigationTitle(AppTab.myList.title)
        .searchable(text: $filterText, prompt: "Rechercher dans Ma liste")
        // Always here, empty list or not: the calendar is the page's own tool, not a row's accessory.
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { RemindersButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showsCalendar = true } label: { Image(systemName: "calendar") }
                    .accessibilityLabel("Calendrier des sorties")
                    .accessibilityHint("Ouvre le calendrier de votre liste")
            }
        }
    }
}

private struct MobileUpcomingCard: View {
    let entry: CalendarEntry

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            RemoteImage(url: entry.title.backgroundURL, maxPixel: 480, placeholderSymbol: "tv")
                .frame(width: 220, height: 124)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
            Text(entry.title.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.Palette.textPrimary).lineLimit(1)
            Text("\(ReleaseCalendar.dayLabel(entry.date, today: ReleaseCalendar.day(of: Date()))) · \(entry.code ?? "")")
                .font(.caption).foregroundStyle(Theme.Palette.textSecondary)
        }
        .frame(width: 220, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct MobileSearchView: View {
    /// Raised by the tab bar when Recherche is chosen (0 until then).
    let focusRequest: Int
    @State private var model = SearchViewModel()
    @FocusState private var searchFocused: Bool

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if model.trimmedQuery.isEmpty {
                    section("Suggestions", model.suggestions)
                } else if model.hasResults {
                    if let corrected = model.results.correctedQuery {
                        // A misspelt query was searched as the name it most likely meant (ADR 0069).
                        VStack(alignment: .leading, spacing: 2) {
                            (Text("Résultats pour ") + Text("« \(corrected) »").bold())
                                .font(.subheadline)
                            Button("Rechercher « \(model.trimmedQuery) » à la place") { model.searchAsTyped() }
                                .font(.subheadline)
                        }
                        .padding(.horizontal, Theme.Spacing.m)
                    }
                    ForEach(model.sections, id: \.self) { row($0) }
                }
            }
        }
        .overlay {
            if !model.trimmedQuery.isEmpty, model.state == .loaded, !model.hasResults {
                ContentUnavailableView.search(text: model.trimmedQuery)
            } else if !model.trimmedQuery.isEmpty, model.state.isFailure, !model.hasResults {
                // A failed search used to leave a blank page.
                MobileLoadOverlay(state: model.state) { model.retry() }
            }
        }
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Films, séries, acteurs, studios")
        .searchFocused($searchFocused)
        // Choosing the tab opens the search: `initial` covers a view built after the tap (tabs are made on first use).
        .onChange(of: focusRequest, initial: true) { _, request in
            if request > 0 { searchFocused = true }
        }
        .navigationTitle(AppTab.search.title)
        .task {
            #if DEBUG
            // `PLAID_DEBUG_SEARCH="<query>"`: opens on that search, as `-plaidDebugSearch` on the Apple TV.
            if model.query.isEmpty, let preset = ProcessInfo.processInfo.environment["PLAID_DEBUG_SEARCH"] { model.query = preset }
            #endif
            await model.loadSuggestions()
        }
    }

    /// One row per kind of result, films and series first (ADR 0072), each with « Voir tout » in its header.
    @ViewBuilder
    private func row(_ section: SearchSection) -> some View {
        switch section {
        case .movies:
            titles("Films", model.movies, seeAll: model.seeAll(.movie))
        case .series:
            titles("Séries", model.series, seeAll: model.seeAll(.series))
        case .spotlight:
            if let spotlight = model.results.spotlight {
                if let person = spotlight.person {
                    titles(spotlight.title, spotlight.works, seeAll: PersonRoute(member: person, sourceID: nil))
                } else if let studio = spotlight.studio {
                    titles("Films \(spotlight.title)", spotlight.works, seeAll: studio)
                }
            }
        case .people:
            MobileShelfFrame(title: "Personnes") {
                SeeAllLink(value: PeopleSearchRoute(query: model.answeredQuery))
            } content: {
                ForEach(model.results.people) { person in
                    PersonLink(member: person.member, context: "search", diameter: 72) {
                        RemoteImage(url: person.member.photoURL, maxPixel: 300, placeholderSymbol: "person.fill")
                            .frame(width: 72, height: 72)
                            .clipShape(Circle())
                    } caption: {
                        Text(person.member.name).font(.caption.weight(.semibold)).foregroundStyle(Theme.Palette.textPrimary)
                        if let role = person.role {
                            Text(role).font(.caption2).foregroundStyle(Theme.Palette.textTertiary)
                        }
                    }
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(width: 84)
                }
            }
        case .studios:
            MobileShelfFrame(title: "Studios") {
                SeeAllLink(value: StudiosSearchRoute(query: model.answeredQuery, studios: model.results.studios))
            } content: {
                ForEach(model.results.studios.prefix(10)) { hub in
                    NavigationLink(value: hub) { MobileHubCard(hub: hub) }.buttonStyle(.plain)
                }
            }
        }
    }

    private func titles(_ title: String, _ items: [MediaItem], seeAll: some Hashable) -> some View {
        MobileShelfFrame(title: title) {
            SeeAllLink(value: seeAll)
        } content: {
            ForEach(items) { item in
                PosterLink(item: item, context: "search-\(title)") { MobilePoster(item: item) }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [MediaItem]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(title).font(.headline).padding(.horizontal, Theme.Spacing.m)
                MobilePosterGrid(items: items, context: "search-\(title)")
            }
        }
    }
}

#if DEBUG
/// `PLAID_DEBUG_CALENDAR=1` (with `PLAID_DEBUG_FOLLOW`): opens the calendar over whatever tab is showing, to look at it
/// on a fresh simulator that has no tap tool. `PLAID_DEBUG_WATCHED=tmdb:1416:23:7` marks those episodes watched.
/// Debug builds only.
private struct DebugCalendar: ViewModifier {
    @Environment(ProfileStore.self) private var profiles
    @Environment(LibraryStore.self) private var library
    @State private var calendar = ReleaseCalendarModel()
    @State private var shows = false

    func body(content: Content) -> some View {
        content
            .task {
                guard ProcessInfo.processInfo.environment["PLAID_DEBUG_CALENDAR"] != nil else { return }
                let ids = (ProcessInfo.processInfo.environment["PLAID_DEBUG_FOLLOW"] ?? "").split(separator: ",")
                let items = ids.map { MediaItem(id: String($0), name: "", type: $0.hasPrefix("tmdb:157") || $0.hasPrefix("tmdb:2") ? .movie : .series) }
                for mark in (ProcessInfo.processInfo.environment["PLAID_DEBUG_WATCHED"] ?? "").split(separator: ",") {
                    let parts = mark.split(separator: ":")
                    guard parts.count == 4, let season = Int(parts[2]), let number = Int(parts[3]) else { continue }
                    let series = MediaItem(id: "\(parts[0]):\(parts[1])", name: "", type: .series)
                    library.updateProgress(item: series, video: VideoItem(id: String(mark), season: season, episode: number),
                                           position: 1, duration: 1)
                }
                await calendar.load(items: items, profileID: profiles.activeID)
                shows = true
            }
            .sheet(isPresented: $shows) {
                MobileReleaseCalendar(entries: calendar.entries, isLoading: calendar.isLoading, missingCount: calendar.missingCount)
            }
    }
}
#endif
