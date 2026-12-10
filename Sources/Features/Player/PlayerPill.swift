import SwiftUI

/// The player's sober capsule over the picture: « Passer le générique » during the opening titles, shown whether the
/// controls are up or not (ADR 0054).
struct PlayerPill: View {
    let title: String
    let systemImage: String
    /// Apple TV: the click on the picture would press it, so it wears the credits buttons' focus ring. The pill is
    /// not focusable itself (ADR 0054); without the ring nothing showed that the click would skip.
    var looksFocused = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.xs)
            .background(Color.black.opacity(0.55))
            .clipShape(Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(looksFocused ? 1 : 0.2), lineWidth: looksFocused ? 3 : 1) }
            .scaleEffect(Theme.Motion.scale(focused: looksFocused, pressed: false, focusScale: 1.06, reduceMotion: reduceMotion))
            .shadow(color: .black.opacity(looksFocused ? 0.4 : 0), radius: 14, y: 7)
            .animation(Theme.Motion.focus, value: looksFocused)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
    }
}

extension PlayerPill {
    static let skipOpening = PlayerPill(title: "Passer le générique", systemImage: "forward.fill")

    func focusLook(_ focused: Bool) -> PlayerPill {
        var pill = self
        pill.looksFocused = focused
        return pill
    }
}

/// The two choices over the end credits, both players (ADR 0064): « Regarder le générique » and « Épisode suivant »,
/// whose red fill is the countdown. Same capsule as `PlayerPill`, plus a focus ring on the Apple TV.
struct CreditsChoiceStyle: ButtonStyle {
    /// 0…1 for the countdown; nil for « Regarder le générique ».
    var progress: Double?

    func makeBody(configuration: Configuration) -> some View {
        CreditsChoiceBody(configuration: configuration, progress: progress)
    }
}

private struct CreditsChoiceBody: View {
    let configuration: ButtonStyleConfiguration
    let progress: Double?
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            #if os(tvOS)
            .font(Theme.Typography.button)
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
            #else
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, Theme.Spacing.m)
            .frame(minHeight: 44)
            #endif
            .foregroundStyle(.white)
            .background {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Color.black.opacity(0.6)
                        if let progress {
                            // Red only as a fill under white text (ADR 0034). Linear: it is a clock, not a gesture.
                            Theme.Palette.accent.opacity(0.85)
                                .frame(width: proxy.size.width * progress)
                                .animation(.linear(duration: 0.3), value: progress)
                        }
                    }
                }
            }
            .clipShape(Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(isFocused ? 1 : 0.25), lineWidth: isFocused ? 3 : 1) }
            .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: configuration.isPressed, focusScale: 1.06, reduceMotion: reduceMotion))
            .shadow(color: .black.opacity(isFocused ? 0.4 : 0), radius: 14, y: 7)
            .animation(Theme.Motion.focus, value: isFocused)
    }
}

