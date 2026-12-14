import SwiftUI

/// A home whose catalog failed tries again by itself, sooner at first, and tells the Worker why it failed
/// (ADR 0057): nobody should have to relaunch the app, least of all an App Store reviewer.
struct HomeFailureRecovery: ViewModifier {
    let model: HomeViewModel
    @Environment(AuthService.self) private var auth
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
        // The home was filled from the trending list: the reason is worth knowing.
        .onChange(of: model.degradedCode) { _, code in
            if let code { auth.report(.homeFailed, code: code) }
        }
        // ...and the catalogs are asked again after a pause, then at each return to the foreground (ADR 0091).
        .task(id: UpgradeTrigger(degraded: model.degradedCode != nil, active: scenePhase == .active)) {
            guard model.degradedCode != nil, scenePhase == .active else { return }
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            await model.upgradeIfDegraded()
        }
        .onChange(of: model.recoveryCode) { _, code in
            if let code { auth.report(.homeFailed, code: code) }
        }
        .task(id: model.failureCount) {
            guard model.state.isFailure else { return }
            auth.report(.homeFailed, code: model.failureCode)
            try? await Task.sleep(for: HomeViewModel.retryDelay(afterFailures: model.failureCount))
            guard !Task.isCancelled else { return }
            await model.retry()
        }
    }
}

/// Restarts the reduced home's upgrade when it becomes reduced and each time the app comes back to the foreground.
private struct UpgradeTrigger: Hashable {
    let degraded: Bool
    let active: Bool
}
