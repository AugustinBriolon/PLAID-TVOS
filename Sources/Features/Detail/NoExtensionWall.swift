import SwiftUI

/// Tells the Worker, once per install, that a title page said there is no extension to play it (ADR 0092): the
/// launch funnel otherwise only sees the viewers who press « Lecture » anyway.
struct NoExtensionWallReport: ViewModifier {
    let availability: StreamAvailability
    @Environment(AuthService.self) private var auth

    func body(content: Content) -> some View {
        content.onChange(of: availability) { _, value in
            if value == .noExtensions, Self.claimFirstReport() {
                auth.report(.playFailed, code: Self.code)
            }
        }
    }

    static let code = "no_ext:detail"
    private static let reportedKey = "plaid.reported.noExtensionWall"

    /// True the first time only, for the life of the install.
    static func claimFirstReport(defaults: UserDefaults = .standard) -> Bool {
        guard !defaults.bool(forKey: reportedKey) else { return false }
        defaults.set(true, forKey: reportedKey)
        return true
    }
}

extension View {
    func reportsNoExtensionWall(_ availability: StreamAvailability) -> some View {
        modifier(NoExtensionWallReport(availability: availability))
    }
}
