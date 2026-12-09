import SwiftUI

/// The controls on a page's title row (« Calendrier », the Ma liste search, the calendar's month arrows): one height, one
/// capsule, one hairline border, one focus colour, so side by side they read as a set (ADR 0069).
enum HeaderControl {
    /// A control's height; an icon-only one is as wide.
    static let height: CGFloat = 64
    static let font = Font.system(size: 28, weight: .semibold)
    static let borderWidth: CGFloat = 1.5
}

extension View {
    /// The size of a title-row control: its font, a capsule's side padding and the common height. `square` for an icon
    /// alone: as wide as tall.
    func headerControl(square: Bool = false) -> some View {
        font(HeaderControl.font)
            .padding(.horizontal, square ? 0 : Theme.Spacing.m)
            .frame(minWidth: square ? HeaderControl.height : nil)
            .frame(height: HeaderControl.height)
    }
}

/// Glass at rest with a hairline border, white when focused (the remote's focus must read from the couch), and the
/// usual press dip. Liquid Glass from tvOS 26, a translucent capsule before.
struct HeaderControlStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HeaderControlBody(configuration: configuration)
    }
}

private struct HeaderControlBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .foregroundStyle(isFocused ? Color.black : Theme.Palette.textPrimary)
            .headerSurface(isFocused: isFocused)
            .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: configuration.isPressed, focusScale: 1.06, reduceMotion: reduceMotion))
            .animation(Theme.Motion.focus, value: isFocused)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}

extension View {
    /// The capsule behind a title-row control: white when focused, glass and a hairline border at rest.
    @ViewBuilder
    fileprivate func headerSurface(isFocused: Bool) -> some View {
        background {
            if isFocused {
                Capsule().fill(Color.white)
            } else if #available(tvOS 26.0, *) {
                Capsule().fill(Color.clear).glassEffect(.regular, in: Capsule())
            } else {
                Capsule().fill(Theme.Palette.surfaceRaised)
            }
        }
        .overlay {
            if !isFocused {
                Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: HeaderControl.borderWidth)
            }
        }
    }
}

/// A search in the title row: the same capsule as its neighbours, showing the text searched (or what to search for).
/// Clicking opens Apple's keyboard at once: the system text field sits over the capsule, invisible (it is what takes the
/// focus and the click, so the keyboard, « Terminé » and VoiceOver are the platform's own), and the capsule paints.
/// The text follows the keyboard, so the page filters as it is typed and when « Terminé » is chosen (ADR 0071).
struct HeaderSearchField: View {
    @Binding var text: String
    let prompt: String
    var width: CGFloat = 480
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "magnifyingglass")
            Text(text.isEmpty ? prompt : text)
                .lineLimit(1)
                .opacity(text.isEmpty ? 0.6 : 1)
            Spacer(minLength: 0)
        }
        .foregroundStyle(isFocused ? Color.black : Theme.Palette.textPrimary)
        .headerControl()
        .frame(width: width)
        .headerSurface(isFocused: isFocused)
        .overlay {
            TextField(prompt, text: $text)
                .focused($isFocused)
                .opacity(0.02)
                .accessibilityLabel(prompt)
        }
        .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: false, focusScale: 1.06, reduceMotion: reduceMotion))
        .animation(Theme.Motion.focus, value: isFocused)
    }
}
