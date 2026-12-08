import SwiftUI

/// « Nouvelle version disponible » when the App Store sells a newer build, at most once a day (ADR 0078).
struct AppUpdatePrompt: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var storeVersion: String?

    func body(content: Content) -> some View {
        content
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                await check()
            }
            .alert("Nouvelle version disponible", isPresented: Binding(
                get: { storeVersion != nil },
                set: { if !$0 { storeVersion = nil } }
            )) {
                Button("Mettre à jour") { openURL(AppUpdateCheck.appStoreURL) }
                Button("Plus tard", role: .cancel) {}
            } message: {
                Text("Plaid \(storeVersion ?? "") est disponible sur l’App Store, avec les dernières corrections.")
            }
    }

    private func check() async {
        let defaults = UserDefaults.standard
        let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let lastPromptAt = defaults.object(forKey: AppUpdateCheck.lastPromptKey) as? Date
        // Checked before asking Apple: no network call at all on the days the prompt cannot show.
        guard AppUpdateCheck.mayPrompt(lastPromptAt: lastPromptAt, now: Date()), await AppUpdateCheck.isAppStoreBuild() else { return }
        let region = Locale.current.region?.identifier.lowercased() ?? "fr"
        let latest = await AppUpdateCheck.storeVersion(region: region)
        guard AppUpdateCheck.shouldPrompt(current: current, storeVersion: latest, lastPromptAt: lastPromptAt, now: Date()) else { return }
        defaults.set(Date(), forKey: AppUpdateCheck.lastPromptKey)
        storeVersion = latest
    }
}

extension View {
    func appUpdatePrompt() -> some View { modifier(AppUpdatePrompt()) }
}
