import SwiftUI

/// iPhone and iPad entry point: same stores and services as the Apple TV app, touch views of its own.
@main
struct PlaidMobileApp: App {
    @State private var profiles: ProfileStore
    @State private var library: LibraryStore
    @State private var extensions: ExtensionStore
    @State private var auth: AuthService
    @State private var syncEngine: CloudSyncEngine

    init() {
        URLCache.shared = URLCache(memoryCapacity: 50 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024)
        let profiles = ProfileStore()
        let library = LibraryStore(profileID: profiles.activeID)
        let extensions = ExtensionStore(profileID: profiles.activeID)
        let auth = AuthService.shared
        _profiles = State(initialValue: profiles)
        _library = State(initialValue: library)
        _extensions = State(initialValue: extensions)
        _auth = State(initialValue: auth)
        _syncEngine = State(initialValue: CloudSyncEngine(auth: auth, profiles: profiles, library: library, extensions: extensions))
    }

    var body: some Scene {
        WindowGroup {
            MobileRootView()
                .environment(profiles)
                .environment(library)
                .environment(extensions)
                .environment(auth)
                .environment(syncEngine)
                .preferredColorScheme(.dark)
                .tint(Theme.Palette.accent)
        }
    }
}
