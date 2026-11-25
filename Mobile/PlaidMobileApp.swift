import SwiftUI

/// iPhone and iPad entry point: same stores and services as the Apple TV app, touch views of its own.
@main
struct PlaidMobileApp: App {
    @State private var profiles: ProfileStore
    @State private var library: LibraryStore
    @State private var extensions: ExtensionStore
    @State private var playback: PlaybackCoordinator
    @State private var auth: AuthService
    @State private var syncEngine: CloudSyncEngine
    @State private var entitlements: EntitlementStore
    @State private var downloads: DownloadStore
    @Environment(\.scenePhase) private var scenePhase

    init() {
        URLCache.shared = URLCache(memoryCapacity: 50 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
        CrashReporter.shared.start()
        let profiles = ProfileStore()
        let library = LibraryStore(profileID: profiles.activeID)
        let extensions = ExtensionStore(profileID: profiles.activeID)
        #if DEBUG
        // Lets a simulator run play something before account sign-in exists on iPhone.
        if let demo = ProcessInfo.processInfo.environment["PLAID_DEMO_EXTENSION"] { extensions.mirror([demo]) }
        #endif
        _playback = State(initialValue: PlaybackCoordinator(service: MediaService(), extensions: extensions, library: library))
        let auth = AuthService.shared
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
                .environment(profiles)
                .environment(library)
                .environment(extensions)
                .environment(playback)
                .environment(auth)
                .environment(syncEngine)
                .environment(entitlements)
                .environment(downloads)
                .preferredColorScheme(.dark)
                // Controls are monochrome, as the HIG advises over rich artwork; red stays a fill (ADR 0034).
                .tint(Theme.Palette.textPrimary)
                .task {
                    await syncEngine.sync()
                    await entitlements.loadProducts()
                }
                // Plan and extensions change elsewhere (portal, Apple TV): refresh on foreground and every minute.
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    while !Task.isCancelled {
                        await syncEngine.refreshAccount()
                        try? await Task.sleep(for: .seconds(60))
                    }
                }
        }
    }
}
