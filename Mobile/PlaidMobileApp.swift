import SwiftUI
import TipKit

/// iPhone and iPad entry point: same stores and services as the Apple TV app, touch views of its own.
@main
struct PlaidMobileApp: App {
    @UIApplicationDelegateAdaptor(PlaidMobileAppDelegate.self) private var appDelegate
    @State private var profiles: ProfileStore
    @State private var library: LibraryStore
    @State private var extensions: ExtensionStore
    @State private var playback: PlaybackCoordinator
    @State private var auth: AuthService
    @State private var syncEngine: CloudSyncEngine
    @State private var entitlements: EntitlementStore
    @State private var downloads: DownloadStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var profileLocks = ProfileLockStore()
    @State private var backgroundedAt: Date?

    init() {
        URLCache.shared = URLCache(memoryCapacity: 50 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
        CrashReporter.shared.start()
        #if DEBUG
        PerfTour.runIfAsked()
        #endif
        #if DEBUG
        // `PLAID_DEBUG_RESET_TIPS=1`: the tips already seen on this device show again.
        if ProcessInfo.processInfo.environment["PLAID_DEBUG_RESET_TIPS"] != nil { try? Tips.resetDatastore() }
        #endif
        try? Tips.configure()
        Task { await PendingCastReports.shared.resend { try await AuthService.shared.send($0, platform: "ios") } }
        let profiles = ProfileStore()
        let library = LibraryStore(profileID: profiles.activeID)
        let extensions = ExtensionStore(profileID: profiles.activeID)
        #if DEBUG
        // Lets a simulator run play something before account sign-in exists on iPhone.
        if let demo = ProcessInfo.processInfo.environment["PLAID_DEMO_EXTENSION"] { extensions.mirror([demo]) }
        #endif
        let playback = PlaybackCoordinator(service: MediaService(), extensions: extensions, library: library)
        _playback = State(initialValue: playback)
        let auth = AuthService.shared
        // Launch funnel (ADR 0056): each step is counted once per install, failures every time.
        auth.reportOnce(.firstOpen)
        auth.reportDaily(.dayActive) // retention cohorts (ADR 0096); again on each return to the foreground
        playback.onFirstPlay = { auth.reportOnce(.firstPlay) }
        playback.onPlaybackFailed = { auth.report(.playFailed, code: $0) }
        _profiles = State(initialValue: profiles)
        _library = State(initialValue: library)
        _extensions = State(initialValue: extensions)
        _auth = State(initialValue: auth)
        _syncEngine = State(initialValue: CloudSyncEngine(auth: auth, profiles: profiles, library: library, extensions: extensions))
        _entitlements = State(initialValue: EntitlementStore(auth: auth))
        _downloads = State(initialValue: DownloadStore())
    }

    var body: some Scene {
        WindowGroup {
            MobileRootView()
                .debugTrackSheet()
                .debugSourceList()
                .debugCastRefusal()
                .appUpdatePrompt()
                .environment(profiles)
                .environment(profileLocks)
                .environment(library)
                .environment(extensions)
                .environment(playback)
                .environment(auth)
                .environment(syncEngine)
                .environment(entitlements)
                .environment(downloads)
                .environment(\.posterIsSeen) { [library] item in
                    AppPreferences.shared.dimSeenTitles && library.isSeen(anyOf: [item.id])
                }
                .preferredColorScheme(.dark)
                // Controls are monochrome, as the HIG advises over rich artwork; red stays a fill (ADR 0034).
                .tint(Theme.Palette.textPrimary)
                .task {
                    await syncEngine.sync()
                    await entitlements.loadProducts()
                }
                // Plan and extensions change elsewhere (portal, Apple TV): one light request on foreground and every
                // minute, which reloads the account only when something changed (ADR 0063).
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
                        _ = await syncEngine.pulse(receivesCast: false)
                        try? await Task.sleep(for: .seconds(60))
                    }
                }
        }
    }
}
