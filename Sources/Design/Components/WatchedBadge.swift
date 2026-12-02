import SwiftUI

/// The check in the corner of something already watched: an episode in a series' list, a release in the calendar.
struct WatchedBadge: View {
    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 30))
            .foregroundStyle(.white, Theme.Palette.accent)
            .padding(Theme.Spacing.s)
            .accessibilityLabel("Vu")
    }
}
