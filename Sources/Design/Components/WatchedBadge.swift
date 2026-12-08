import SwiftUI

/// The check in the corner of something already watched: an episode in a series' list, a release in the calendar,
/// a seen title's poster.
struct WatchedBadge: View {
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: size))
            .foregroundStyle(.white, Theme.Palette.accent)
            .padding(size / 4)
            .accessibilityLabel("Vu")
    }
}

/// A seen title's poster fades, with the check so the state does not rely on brightness alone (ADR 0080).
struct SeenPosterFade: ViewModifier {
    let item: MediaItem
    var badgeSize: CGFloat = 30
    /// The focused poster (Apple TV) is shown whole.
    var isFocused = false
    @Environment(\.posterIsSeen) private var isSeen

    func body(content: Content) -> some View {
        let seen = isSeen(item)
        content
            .opacity(seen && !isFocused ? Theme.Card.seenOpacity : 1)
            .overlay(alignment: .topTrailing) { if seen { WatchedBadge(size: badgeSize) } }
            .accessibilityValue(seen ? "Vu" : "")
    }
}

extension View {
    func seenPosterFade(_ item: MediaItem, badgeSize: CGFloat = 30, isFocused: Bool = false) -> some View {
        modifier(SeenPosterFade(item: item, badgeSize: badgeSize, isFocused: isFocused))
    }
}

extension EnvironmentValues {
    /// Whether a poster's title was already seen: set once at each app's root from the library and the viewer's
    /// setting, so every row and grid follows it without each screen passing it down (ADR 0080).
    @Entry var posterIsSeen: (MediaItem) -> Bool = { _ in false }
}
