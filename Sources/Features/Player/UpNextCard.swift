import SwiftUI

/// « Épisode suivant », shown over the credits whether the controls are up or not (ADR 0054). Sober on purpose: the
/// red fill grows with the countdown and, when it is full, the next episode starts.
struct UpNextCard: View {
    /// 0…1.
    let progress: Double

    var body: some View {
        Label("Épisode suivant", systemImage: "forward.end.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.xs)
            .background {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Color.black.opacity(0.55)
                        // Red only as a fill under white text (ADR 0034). Linear: it is a clock, not a gesture.
                        Theme.Palette.accent.opacity(0.85)
                            .frame(width: proxy.size.width * progress)
                            .animation(.linear(duration: 0.3), value: progress)
                    }
                }
            }
            .clipShape(Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 1) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Épisode suivant")
            .accessibilityValue("Lancement automatique dans \(Int(((1 - progress) * UpNext.countdown).rounded(.up))) secondes")
    }
}
