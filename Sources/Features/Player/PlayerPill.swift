import SwiftUI

/// The player's sober capsule over the picture: « Épisode suivant » (its red fill grows with the countdown and, when
/// full, the next episode starts) and « Passer le générique » (no fill). Shown whether the controls are up or not
/// (ADR 0054).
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
    static func upNext(progress: Double) -> PlayerPill {
        PlayerPill(title: "Épisode suivant", systemImage: "forward.end.fill", progress: progress)
    }

    static let skipOpening = PlayerPill(title: "Passer le générique", systemImage: "forward.fill")
}
