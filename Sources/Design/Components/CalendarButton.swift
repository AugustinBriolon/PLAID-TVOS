import SwiftUI

/// The calendar of releases, an icon and its name: the thin glass control at the end of the « Ma liste » title row. Liquid Glass
/// from tvOS 26, a translucent capsule before.
struct CalendarButton: View {
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "calendar")
                Text("Calendrier")
            }
            .font(.system(size: 28, weight: .semibold))
            .padding(.horizontal, Theme.Spacing.m)
            .frame(height: 64)
        }
        .buttonStyle(ThinGlassStyle(reduceMotion: reduceMotion))
        .accessibilityLabel("Calendrier des sorties")
        .accessibilityHint("Ouvre le calendrier de votre liste")
    }
}

/// Glass at rest, white when focused (the remote's focus must read from the couch), and the usual press dip.
private struct ThinGlassStyle: ButtonStyle {
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        ThinGlassBody(configuration: configuration, reduceMotion: reduceMotion)
    }
}

private struct ThinGlassBody: View {
    let configuration: ButtonStyleConfiguration
    let reduceMotion: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .foregroundStyle(isFocused ? Color.black : Theme.Palette.textPrimary)
            .background { surface }
            .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: configuration.isPressed, focusScale: 1.06, reduceMotion: reduceMotion))
            .animation(Theme.Motion.focus, value: isFocused)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }

    @ViewBuilder
    private var surface: some View {
        if isFocused {
            Capsule().fill(Color.white)
        } else if #available(tvOS 26.0, *) {
            Capsule().fill(Color.clear).glassEffect(.regular, in: Capsule())
        } else {
            Capsule().fill(Theme.Palette.surfaceRaised)
        }
    }
}
