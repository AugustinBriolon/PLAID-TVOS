import SwiftUI

/// Moves focus to the navigation rail; pages call it when Menu is pressed on their root screen.
/// A reference type, so the environment value never changes identity and pages are not re-rendered.
final class RailOpener {
    /// Shared default for views outside the root (previews, tests): does nothing.
    nonisolated(unsafe) static let inert = RailOpener()
    var open: () -> Void = {}
}

/// Suppresses the nav rail as a focus candidate while Settings detail (not the rail) owns focus.
/// `railFocused` must win: blocking the rail while it holds focus disables every icon and the enter-snap
/// then pins focus on `selected` (felt as “stuck on Accueil”).
@Observable final class RailBlocker {
    nonisolated(unsafe) static let inert = RailBlocker()
    var detailBlocksRail = false
    var railFocused = false
    var isBlocked: Bool { detailBlocksRail && !railFocused }
}

/// What Menu does while the rail holds the focus (ADR 0082).
enum RailMenuAction: Equatable {
    /// The rail was reached with an arrow: Menu takes the viewer back to the page.
    case returnToPage
    /// The press came in a burst with the one that opened the rail: swallowed, it never leaves the app.
    case absorb
    /// The rail stands on another destination: Menu moves it to Accueil, the one place Menu leaves from.
    case goHome
    /// The rail stands on Accueil and has settled: Menu keeps its system meaning.
    case leaveApp

    /// How long the rail must stand before Menu may leave the app. A double press lands 150–350 ms apart; a viewer
    /// who sees the rail open and decides to leave takes longer than a visual reaction (~250 ms) plus the press.
    static let settleDelay: Duration = .milliseconds(700)

    static func resolve(openedByMenu: Bool, settled: Bool, selected: AppTab) -> RailMenuAction {
        guard openedByMenu else { return .returnToPage }
        guard settled else { return .absorb }
        return selected == .home ? .leaveApp : .goHome
    }
}

extension EnvironmentValues {
    @Entry var railOpener: RailOpener = .inert
    @Entry var railBlocker: RailBlocker = .inert
}

extension View {
    /// Menu on a page's root screen opens the rail. Disable while a destination is pushed so Menu pops.
    func opensRailOnExit(when enabled: Bool = true) -> some View {
        modifier(OpensRailOnExit(enabled: enabled))
    }
}

private struct OpensRailOnExit: ViewModifier {
    var enabled: Bool = true
    @Environment(\.railOpener) private var opener

    func body(content: Content) -> some View {
        content.onExitCommand(perform: enabled ? { opener.open() } : nil)
    }
}

/// Icon rail navigation and the app-wide player presentation.
struct RootView: View {
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(ProfileStore.self) private var profiles
    @Environment(LibraryStore.self) private var library
    @Environment(ExtensionStore.self) private var extensions
    @Environment(CloudSyncEngine.self) private var syncEngine
    @Environment(AuthService.self) private var auth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected: AppTab = .home
    /// `-plaidDebugPaywall YES` (Debug builds): opens the pricing page at launch, for the focus audit.
    @State private var showsDebugPaywall = false
    /// Pages are created on first visit and then kept alive, so they keep their data and scroll position.
    @State private var visited: Set<AppTab> = [.home]
    @State private var router = NavigationRouter()
    @Environment(\.resetFocus) private var resetFocus
    @Namespace private var contentScope
    @State private var opener = RailOpener()
    /// A title the Top Shelf asked to show: the home page pushes its detail page.
    @State private var linkedTitle: MediaItem?
    /// The rail is the left-most focusable view: enabled from the start it wins the focus at launch (the page
    /// is still loading) and after a selection, and `resetFocus` cannot take it back (measured on device).
    /// So it becomes focusable once a page element has held focus (`railReady`) and is switched off between
    /// a selection and the next page focus (`railSuppressed`). From then on moving left from any card reaches it.
    @State private var railReady = false
    @State private var railSuppressed = false
    @State private var railBlocker = RailBlocker()
    /// The icon the focus just left the rail from, until the move that left it is known.
    @State private var railLeftFrom: AppTab?
    /// The icon a long swipe left through the rail's top or bottom: given back as is, not snapped to `selected`.
    @State private var restoringRailTab: AppTab?
    /// The rail was opened with Menu (from a page's root), not reached with an arrow.
    @State private var railOpenedByMenu = false
    /// The Menu-opened rail has stood long enough for Menu to leave the app (`RailMenuAction.settleDelay`).
    @State private var railMenuSettled = false
    /// Bumped each time the Menu-opened rail moves, so the settle delay starts again.
    @State private var railMenuEpoch = 0
    /// The viewer asked for the rail: « left » with nothing left of the focus on the page, or Menu. Without it the rail
    /// stays off, so « up » or « down » with nothing above or below can no longer land on it (focus audit, 2026-11-27).
    @State private var railRequested = false
    private var railEnabled: Bool {
        railReady && !railSuppressed && !railBlocker.isBlocked && (railRequested || railFocus != nil)
    }
    @FocusState private var railFocus: AppTab?

    var body: some View {
        @Bindable var playback = playback
        ZStack(alignment: .leading) {
            Theme.Palette.canvas.ignoresSafeArea()
            pages.focusScope(contentScope)
                .fullScreenCover(isPresented: Binding(
                    get: { auth.showsWelcome },
                    // Menu on the welcome screen means "not now", like "Continuer sans compte".
                    set: { if !$0 && !auth.isAuthenticated { syncEngine.continueWithoutAccount() } }
                )) {
                    WelcomeView()
                }
            restingRailScrim
            railScrim
            // Icons live in the screen margin (outside the safe area), left of every page's content,
            // so the rail never overlaps a card the focus engine could confuse with it.
            NavRail(
                selected: selected,
                profileName: profiles.active.name,
                profileAvatar: profiles.active.avatar,
                isAtRoot: { router.isAtRoot(for: $0) },
                focus: $railFocus,
                onSelect: select
            )
                .padding(.leading, Theme.Rail.leading)
                .ignoresSafeArea(edges: .leading)
                .disabled(!railEnabled)
                // ADR 0082: Menu leaves the app only from a Menu-opened rail standing on Accueil for a moment. A burst
                // of presses (double press, a pop then a reflex Menu) is swallowed; another destination goes to Accueil.
                // Reached with an arrow (often an « up » from the top of a page), Menu returns to the page (ADR 0061).
                .onExitCommand(perform: railMenuHandler)
                .task(id: railMenuEpoch) {
                    guard railOpenedByMenu else { return }
                    do { try await Task.sleep(for: RailMenuAction.settleDelay) } catch { return }
                    railMenuSettled = true
                }
        }
        .environment(\.railOpener, opener)
        .environment(\.railBlocker, railBlocker)
        // Progress saved under TMDB's numbering follows the add-ons' (ADR 0048), before « Reprendre la lecture » is used.
        .task(id: profiles.activeID) { await EpisodeNumbering.migrateProgress(library: library, service: MediaService()) }
        // Each profile has its own list and progress: follow the active one.
        .onChange(of: profiles.activeID) { _, id in
            library.switchProfile(to: id)
            extensions.switchProfile(to: id)
            TopShelfRefresher.refresh()
            syncEngine.triggerPushDebounced()
        }
        // The Top Shelf shows the profile's "Reprendre la lecture": refresh it when a playback ends.
        .onChange(of: playback.session == nil) { _, ended in
            if ended {
                TopShelfRefresher.refresh()
                syncEngine.triggerPushDebounced()
            }
        }
        .onChange(of: library.syncRevision) {
            TopShelfRefresher.refresh()
            // While a title plays this fires every 10 s with the saved position: sent once a minute (ADR 0063).
            syncEngine.triggerPushDebounced(duringPlayback: playback.session != nil)
        }
        // Creating, renaming or deleting a profile must reach the account too (ADR 0023).
        .onChange(of: profiles.profiles) {
            syncEngine.triggerPushDebounced()
        }
        // Auth cleared (revoked session / expired token): tear down playback so Welcome cannot
        // sit on top of a still-audible player, and a later play cannot stack a second VLC instance.
        .onChange(of: auth.isAuthenticated) { _, signedIn in
            if !signedIn { playback.close() }
        }
        // The account's profiles replaced this device's first-launch profile: ask who is watching.
        .onChange(of: profiles.adoptionCount) {
            select(.profiles)
        }
        .onOpenURL(perform: open)
        // « Rechercher … dans Plaid » asked to Siri: show the Search tab, which takes the term (VoiceSearch).
        .onChange(of: VoiceSearch.shared.term) { _, term in
            guard term != nil else { return }
            playback.close()
            if selected != .search { select(.search) }
        }
        .fullScreenCover(isPresented: $showsDebugPaywall) { SubscriptionPaywallView() }
        // The system search keyboard cannot carry its own handler, so on Search's root screen Menu is
        // caught here. Everywhere else it is either a page handler (`opensRailOnExit`), a pushed screen
        // (Menu goes back: a root handler would swallow it, measured on device) or the rail itself
        // (Menu keeps its system meaning: leave the app).
        .onExitCommand(perform: railFocus == nil && selected == .search && router.isAtRoot(for: .search) ? { opener.open() } : nil)
        .onAppear {
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "plaidDebugPaywall") { showsDebugPaywall = true }
            // Store-screenshot automation: open a destination at launch (Debug builds only).
            if let name = UserDefaults.standard.string(forKey: "plaidDebugTab"),
               let tab = AppTab.allCases.first(where: { "\($0)" == name }) {
                select(tab)
            }
            // "movie:tt0816692" or "series:tt0903747": opens that title page without it being in the library.
            if let spec = UserDefaults.standard.string(forKey: "plaidDebugTitle") {
                let parts = spec.split(separator: ":", maxSplits: 1).map(String.init)
                if parts.count == 2, let type = MediaType(rawValue: parts[0]) {
                    router.homePath = NavigationPath([MediaItem(id: parts[1], name: "", type: type)])
                } else if parts.count == 2, parts[0] == "saga", let collectionID = Int(parts[1]) {
                    // `saga:<TMDB collection id>`: the saga page, loaded from TMDB like from the home row.
                    router.homePath = NavigationPath([SagaCollection(id: "collection:\(collectionID)", tmdbCollectionID: collectionID,
                                                                     name: "", overview: nil, posterPath: nil, backdropPath: nil, partsCount: 0)])
                }
            }
            // A direct https link: lets the focus audit play a freely licensed multi-track file.
            if let link = UserDefaults.standard.string(forKey: "plaidDebugPlayURL") {
                let item = MediaItem(id: PlaybackCoordinator.testLinkItemID, name: "Film de test", type: .movie)
                // `-plaidDebugReferer <url>`: the link's server asks for this Referer, as some extensions' do.
                let hints = UserDefaults.standard.string(forKey: "plaidDebugReferer").map {
                    StreamBehaviorHints(proxyHeaders: StreamProxyHeaders(request: ["Referer": $0]))
                }
                Task { await playback.play(item: item, preferred: StreamItem(name: "Test", url: link, behaviorHints: hints)) }
            }
            // `-plaidDebugPlayEpisodes <url>` (`-plaidDebugStartAt <seconds>`): the test series of `playTestSeries`.
            if let link = UserDefaults.standard.string(forKey: "plaidDebugPlayEpisodes") {
                auth.dismissWelcome()
                Task { await playback.playTestSeries(link: link, startAt: UserDefaults.standard.double(forKey: "plaidDebugStartAt")) }
            }
            if let spec = UserDefaults.standard.string(forKey: "plaidDebugPlay") {
                let parts = spec.split(separator: ":", maxSplits: 1).map(String.init)
                if parts.count == 2, let type = MediaType(rawValue: parts[0]) {
                    Task { await playback.play(item: MediaItem(id: parts[1], name: "", type: type)) }
                }
            }
            #endif
            opener.open = {
                railOpenedByMenu = true
                restartRailMenuSettle()
                railRequested = true
                railReady = true
                railSuppressed = false
                railBlocker.detailBlocksRail = false
                Task { @MainActor in
                    await Task.yield()
                    railFocus = selected
                }
            }
        }
        // Entering the rail from a page lands on the current destination, not on whichever icon is nearest in height.
        .onChange(of: railFocus) { old, new in
            railBlocker.railFocused = (new != nil)
            if new == nil {
                railLeftFrom = old
                railOpenedByMenu = false
                railMenuSettled = false
                railRequested = false
            }
            if new != nil { railBlocker.detailBlocksRail = false }
            if new == restoringRailTab { restoringRailTab = nil; return }
            guard old == nil, let new, new != selected else { return }
            railFocus = selected
        }
        // The focus engine found nothing that way. Swipes and clicks both end here (`onMoveCommand` only sees clicks
        // on the edge of the touch surface, so a swipe to the left edge of a page used to leave the rail unreachable).
        .onReceive(NotificationCenter.default.publisher(for: UIFocusSystem.movementDidFailNotification)) { note in
            guard let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext,
                  !Self.coverIsShown else { return }
            if railFocus == nil, context.previouslyFocusedItem == nil {
                // Nothing held the focus (a cover or a menu just closed, the page's restore still pending): the move
                // failed for that, not because the viewer stood at the left edge. Give the page its focus back.
                resetFocus(in: contentScope)
            } else if railFocus == nil, context.focusHeading.contains(.left) {
                openRailFromPage()
            } else if railFocus != nil, context.focusHeading.contains(.right) {
                // Nothing on the page at that height (top of Accueil, a title page): « right » still leaves the rail.
                returnFocusToPage()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIFocusSystem.didUpdateNotification)) { note in
            let context = note.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext
            guard let context else { return }

            // « Up » or « down » past the rail's first or last icon (a long swipe) found a card of the page below or
            // above it: only « right » leaves the rail, so the focus goes back to the icon it left. Read once the focus
            // state has settled: the notification and the `railFocus` change come in either order.
            let heading = context.focusHeading
            let vertical = heading.intersection([.left, .right]).isEmpty && !heading.intersection([.up, .down]).isEmpty
            Task { @MainActor in
                await Task.yield()
                guard railFocus == nil else { return }
                let tab = railLeftFrom
                railLeftFrom = nil
                guard vertical, let tab else { return }
                restoringRailTab = tab
                railRequested = true
                await Task.yield()
                railFocus = tab
            }

            // A page element took the focus: the rail may now be reached by moving left.
            guard railFocus == nil, context.nextFocusedItem != nil else { return }
            railReady = true
            railSuppressed = false
        }
        .overlay {
            if let item = playback.resolvingItem {
                ResolvingView(item: item)
                    .transition(.opacity)
            }
        }
        .animation(Theme.Motion.fade, value: playback.isResolving)
        .fullScreenCover(isPresented: Binding(
            get: { playback.session != nil },
            set: { if !$0 { playback.close() } }
        )) {
            if let session = playback.session {
                PlayerView(session: session, playback: playback).ignoresSafeArea()
            }
        }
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
    }

    private var pages: some View {
        ZStack {
            ForEach(AppTab.allCases, id: \.self) { tab in
                if visited.contains(tab) {
                    page(for: tab)
                        .transition(.identity)
                        .opacity(tab == selected ? 1 : 0)
                        .zIndex(tab == selected ? 1 : 0)
                        // Hidden pages must not hold focus or be read by VoiceOver.
                        .disabled(tab != selected)
                        .accessibilityHidden(tab != selected)
                }
            }
        }
    }

    @ViewBuilder
    private func page(for tab: AppTab) -> some View {
        switch tab {
        case .home: HomeView(scope: nil, path: router.path(for: .home), linkedTitle: $linkedTitle)
        case .movies: HomeView(scope: .movie, path: router.path(for: .movies))
        case .series: HomeView(scope: .series, path: router.path(for: .series))
        case .myList: MyListView(path: router.path(for: .myList))
        case .search: SearchView(path: router.path(for: .search), atRoot: Binding(
            get: { router.isAtRoot(for: .search) },
            set: { _ in }
        ))
        case .settings: SettingsView(isActive: selected == .settings)
        case .profiles: ProfilesView(onSwitched: { select(.home) })
        }
    }

    /// Subtle resting canvas gradient anchoring the collapsed rail before horizontal shelf fades meet it.
    private var restingRailScrim: some View {
        LinearGradient(
            stops: [
                .init(color: Theme.Palette.canvas.opacity(0.96), location: 0.0),
                .init(color: Theme.Palette.canvas.opacity(0.90), location: 0.64),
                .init(color: Theme.Palette.canvas.opacity(0.42), location: 0.84),
                .init(color: .clear, location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(width: 124)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Soft progressive fade so titles stay crisp over bright hero artwork while the rail is expanded.
    private var railScrim: some View {
        LinearGradient(
            stops: [
                .init(color: .black.opacity(0.92), location: 0.0),
                .init(color: .black.opacity(0.85), location: 0.30),
                .init(color: .black.opacity(0.50), location: 0.65),
                .init(color: .black.opacity(0.15), location: 0.85),
                .init(color: .clear, location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .frame(width: 680)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(railFocus != nil ? 1 : 0)
        .animation(reduceMotion ? nil : Theme.Motion.panel, value: railFocus != nil)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Top Shelf links (ADR 0016): the Play button resumes or plays, selecting an item shows its page.
    private func open(_ url: URL) {
        switch TopShelfLink(url: url) {
        case .resume(let id):
            guard let entry = library.progress(for: id) else { return }
            showPage(of: entry.item)
            Task { await playback.play(item: entry.item, video: entry.video) }
        case .play(let id):
            guard let item = library.item(withID: id) else { return }
            showPage(of: item)
            Task { await playback.play(item: item) }
        case .details(let id):
            guard let item = library.item(withID: id) else { return }
            showPage(of: item)
        case nil:
            break
        }
    }

    /// A title on top of Accueil. Played from the Top Shelf, it waits under the player (ADR 0099).
    private func showPage(of item: MediaItem) {
        playback.close()
        if selected != .home { select(.home) }
        router.homePath = NavigationPath([item])
    }

    private func select(_ tab: AppTab) {
        if selected == tab {
            // Contrat Apple HIG Pop to Root: re-sélectionner l'onglet actif dépile immédiatement la navigation.
            if !router.isAtRoot(for: tab) {
                withAnimation(Theme.Motion.fade) {
                    router.popToRoot(for: tab)
                }
                returnFocusToPage()
                return
            }
        }
        visited.insert(tab)
        withAnimation(Theme.Motion.fade) { selected = tab }
        returnFocusToPage()
    }

    /// A full-screen cover (player, calendar, welcome, pricing) owns the remote: its edges never open the rail.
    private static var coverIsShown: Bool {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?
            .rootViewController?.presentedViewController != nil
    }

    /// Nil hands Menu to the system, which leaves the app: only once `RailMenuAction` says so.
    private var railMenuHandler: (() -> Void)? {
        guard railFocus != nil else { return nil }
        switch RailMenuAction.resolve(openedByMenu: railOpenedByMenu, settled: railMenuSettled, selected: selected) {
        case .returnToPage: return { returnFocusToPage() }
        case .absorb: return {}
        case .goHome: return { goHomeInRail() }
        case .leaveApp: return nil
        }
    }

    /// Accueil is the one place Menu leaves from: the rail stays open, moves to it and settles again.
    private func goHomeInRail() {
        visited.insert(.home)
        withAnimation(Theme.Motion.fade) { selected = .home }
        restoringRailTab = .home
        railFocus = .home
        restartRailMenuSettle()
    }

    private func restartRailMenuSettle() {
        railMenuSettled = false
        railMenuEpoch += 1
    }

    /// « Left » found nothing left of the focus on the page: the rail opens on the current destination.
    private func openRailFromPage() {
        Task { @MainActor in
            railRequested = true
            railReady = true
            railSuppressed = false
            await Task.yield()
            railFocus = selected
        }
    }

    /// Leaves the rail: disable it, then ask the focus engine to settle on the page.
    /// (Disabling alone leaves the focus on the dead rail until the next key press.)
    private func returnFocusToPage() {
        railSuppressed = true
        railFocus = nil
        Task { @MainActor in
            await Task.yield()
            resetFocus(in: contentScope)
            // A page with nothing focusable (still loading) must not keep the rail off forever.
            try? await Task.sleep(for: .seconds(2))
            railSuppressed = false
        }
    }
}
