import SwiftUI

/// « Voir tout » at the end of a row's title line, as on the iPhone (ADR 0072): words and a chevron at rest, nothing
/// around them, so a page of rows stays a page of pictures; the white capsule of every focused control when the
/// remote is on it. « Up » from any card of the row reaches it (the title line is a focus section); from outside the
/// row it does not take the focus, so « down » a page goes from cards to cards.
struct SeeAllLink<Value: Hashable>: View {
    let value: Value
    @Environment(\.shelfRowIsActive) private var rowIsActive
    @FocusState private var isFocused: Bool
    /// The link was the last thing focused in its row: coming back from the page it opened, the focus returns to it.
    @State private var heldFocus = false

    var body: some View {
        NavigationLink(value: value) {
            HStack(spacing: Theme.Spacing.xs) {
                Text("Voir tout")
                Image(systemName: "chevron.right").font(.system(size: 20, weight: .bold))
            }
            .font(Theme.Typography.caption.weight(.semibold))
            .padding(.horizontal, Theme.Spacing.m)
            .frame(height: 52)
        }
        .buttonStyle(SeeAllLinkStyle())
        .focused($isFocused)
        // Reached by « up » from the row's cards, never by accident on the way down the page.
        .disabled(!rowIsActive && !heldFocus)
        .onChange(of: isFocused) { _, focused in if focused { heldFocus = true } }
        .onChange(of: rowIsActive) { _, active in if active, !isFocused { heldFocus = false } }
        .accessibilityLabel("Voir tout")
        .accessibilityHint("Ouvre tous les résultats de cette rangée")
    }
}

private struct SeeAllLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { SeeAllLinkBody(configuration: configuration) }
}

private struct SeeAllLinkBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            // Not dimmed while it waits for its row: it is a label then, and must read as one.
            .foregroundStyle(isFocused ? Color.black : Theme.Palette.textSecondary)
            .background { if isFocused { Capsule().fill(Color.white) } }
            .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: configuration.isPressed, focusScale: 1.06, reduceMotion: reduceMotion))
            .animation(Theme.Motion.focus, value: isFocused)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}
