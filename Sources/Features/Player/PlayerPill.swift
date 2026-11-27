import SwiftUI

/// The player's sober capsule over the picture: « Passer le générique » during the opening titles, shown whether the
/// controls are up or not (ADR 0054).
struct PlayerPill: View {
    let title: String
    let systemImage: String
    /// 0…1 for a countdown; nil for a plain button.
    var progress: Double?

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.xs)
            .background {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Color.black.opacity(0.55)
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
            .overlay { Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(progress.map { "Lancement automatique dans \(Int(((1 - $0) * UpNext.countdown).rounded(.up))) secondes" } ?? "")
    }
}

extension PlayerPill {
    static let skipOpening = PlayerPill(title: "Passer le générique", systemImage: "forward.fill")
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

extension CreditsChoiceStyle {
    /// What VoiceOver reads on « Épisode suivant » while it fills.
    static func countdownValue(_ progress: Double) -> String {
        "Lancement automatique dans \(Int(((1 - progress) * UpNext.countdown).rounded(.up))) secondes"
    }
}
