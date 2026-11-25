import SwiftUI

/// A home whose catalog failed tries again by itself, sooner at first, and tells the Worker why it failed
/// (ADR 0057): nobody should have to relaunch the app, least of all an App Store reviewer.
struct HomeFailureRecovery: ViewModifier {
    let model: HomeViewModel
    @Environment(AuthService.self) private var auth

    func body(content: Content) -> some View {
        content.task(id: model.failureCount) {
            guard model.state.isFailure else { return }
            auth.report(.homeFailed, code: model.failureCode)
            try? await Task.sleep(for: HomeViewModel.retryDelay(afterFailures: model.failureCount))
            guard !Task.isCancelled else { return }
            await model.retry()
        }
    }
}
