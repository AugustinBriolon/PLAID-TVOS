import SwiftUI

/// « Épisode suivant », shown over the credits whether the controls are up or not (ADR 0054). The red fill grows
/// with the countdown: when it is full, the next episode starts.
struct UpNextCard: View {
    let episode: VideoItem
    /// 0…1.
    let progress: Double
    /// The Apple TV starts it with a click on the picture and has no pointer: the hint says so.
    var hint: String?

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "forward.end.fill")
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Épisode suivant").font(.caption.weight(.semibold)).opacity(0.85)
                Text([episode.code, episode.cleanName].compactMap { $0 }.joined(separator: " · "))
                    .font(.headline)
                    .lineLimit(1)
                if let hint { Text(hint).font(.caption).opacity(0.75) }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.vertical, Theme.Spacing.s)
        .frame(minWidth: 260, alignment: .leading)
        .background {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Color.black.opacity(0.72)
                    // Red only as a fill under white text (ADR 0034). Linear: it is a clock, not a gesture.
                    Theme.Palette.accent
                        .frame(width: proxy.size.width * progress)
                        .animation(.linear(duration: 0.3), value: progress)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Épisode suivant, \(episode.code)")
        .accessibilityValue("Lancement automatique dans \(Int((1 - progress) * UpNext.countdown)) secondes")
    }
}
