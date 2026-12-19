import SwiftUI

@main
struct PlaidApp: App {
    @State private var profiles: ProfileStore
    @State private var library: LibraryStore
    @State private var extensions: ExtensionStore
    @State private var playback: PlaybackCoordinator
    @State private var auth: AuthService
    @State private var syncEngine: CloudSyncEngine
    @State private var entitlements: EntitlementStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var profileLocks = ProfileLockStore()
    @State private var backgroundedAt: Date?

    init() {
        // Enregistrement de la locale et des langues pour la dictée et le clavier système tvOS
        UserDefaults.standard.register(defaults: [
            "AppleLanguages": ["fr", "en"],
            "AppleLocale": "fr_FR"
        ])

        // Posters and backdrops are re-shown constantly while browsing rows; keep them on disk.
        URLCache.shared = URLCache(memoryCapacity: 50 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
        #if DEBUG
        PerfTour.runIfAsked()
        #endif
        let profiles = ProfileStore()
        let library = LibraryStore(profileID: profiles.activeID)
        _profiles = State(initialValue: profiles)
        let extensions = ExtensionStore(profileID: profiles.activeID)
        _library = State(initialValue: library)
        _extensions = State(initialValue: extensions)
        let playback = PlaybackCoordinator(service: MediaService(), extensions: extensions, library: library)
        _playback = State(initialValue: playback)

        let auth = AuthService.shared
        _auth = State(initialValue: auth)
        // Launch funnel (ADR 0056): each step is counted once per install, failures every time.
        auth.reportOnce(.firstOpen)
        auth.reportDaily(.dayActive) // retention cohorts (ADR 0096); again on each return to the foreground
        playback.onFirstPlay = { auth.reportOnce(.firstPlay) }
        playback.onPlaybackFailed = { auth.report(.playFailed, code: $0) }
        playback.onCastOutcome = { id, started, message in
            Task { await auth.reportCastOutcome(id: id, started: started, message: message) }
        }
        let sync = CloudSyncEngine(auth: auth, profiles: profiles, library: library, extensions: extensions)
        _syncEngine = State(initialValue: sync)
        _entitlements = State(initialValue: EntitlementStore(auth: auth))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(profiles)
                .environment(profileLocks)
                .environment(library)
                .environment(extensions)
                .environment(playback)
                .environment(auth)
                .environment(syncEngine)
                .environment(entitlements)
                .environment(\.posterIsSeen) { [library] item in
                    AppPreferences.shared.dimSeenTitles && library.isSeen(anyOf: [item.id])
                }
                .preferredColorScheme(.dark)
                .task {
                    // Synchronisation silencieuse au lancement si un compte est connecté
                    if auth.isAuthenticated {
                        await syncEngine.sync()
                    }
                    await entitlements.loadProducts()
                }
                // One light request every 10 s while Plaid is open (ADR 0063): it picks up what a phone hands to this
                // Apple TV (ADR 0060) and reloads the account when a plan or an extension changed elsewhere.
                // A locked profile asks for its code again after a long absence.
                .onChange(of: scenePhase) { _, phase in
                    if phase == .background { backgroundedAt = Date() }
                    if phase == .active { auth.reportDaily(.dayActive) }
                    if phase == .active, let backgroundedAt {
                        profileLocks.appBecameActive(after: Date().timeIntervalSince(backgroundedAt))
                        self.backgroundedAt = nil
                    }
                }
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    // Beside the pulse, not before it: a slow sync must not delay a « Lire sur… » request.
                    Task { await syncEngine.syncIfStale() }
                    while !Task.isCancelled {
                        if let cast = await syncEngine.pulse(receivesCast: true) {
                            await playback.play(cast)
                        }
                        try? await Task.sleep(for: .seconds(10))
                    }
                }
        }
    }
}
