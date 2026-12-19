import SwiftUI

/// The player laid over the tabs, growing out of the « lecture en cours » bar and shrinking back into it, as the Music
/// app's player does. A swipe down follows the finger and reduces it past a quarter of the screen (or a flick).
///
/// Not a full-screen cover: iOS takes the screen under a cover away while it is up, so the bar was not there when the
/// cover's zoom looked for it, and the player shrank into the middle of the screen (screen recordings, 2026-12-19).
struct ExpandingPlayer<Content: View>: View {
    /// 0: in the bar; 1: the whole screen.
    @Binding var expansion: CGFloat
    /// The bar's frame on screen; zero when it is not laid out yet.
    let barFrame: CGRect
    /// The viewer swiped the player down far enough.
    let onSwipeDown: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set once a drag is known to go down rather than across, as on the time bar.
    @State private var isDraggingDown = false

    var body: some View {
        // Laid out in the safe area, so the player's buttons stay clear of the status bar; its black background
        // reaches the screen's edges by itself.
        GeometryReader { geometry in
            let screen = CGRect(origin: .zero, size: geometry.size)
            content()
                .frame(width: screen.width, height: screen.height)
                .modifier(Expansion(progress: expansion,
                                    from: reduceMotion ? screen : startRect(in: screen, origin: geometry.frame(in: .global).origin),
                                    to: screen))
                .simultaneousGesture(swipeDown(height: screen.height))
        }
    }

    /// The bar in this view's coordinates, or a bar-sized place above the tab bar before the bar is laid out.
    private func startRect(in screen: CGRect, origin: CGPoint) -> CGRect {
        guard barFrame.width > 0 else {
            return CGRect(x: 16, y: screen.height - 110, width: screen.width - 32, height: 52)
        }
        return barFrame.offsetBy(dx: -origin.x, dy: -origin.y)
    }

    private func swipeDown(height: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .global)
            .onChanged { drag in
                if !isDraggingDown {
                    guard drag.translation.height > abs(drag.translation.width) * 1.5 else { return }
                    isDraggingDown = true
                }
                expansion = max(0, 1 - max(0, drag.translation.height) / height)
            }
            .onEnded { drag in
                guard isDraggingDown else { return }
                isDraggingDown = false
                if drag.translation.height > height / 4 || drag.predictedEndTranslation.height > height / 2 {
                    onSwipeDown()
                } else {
                    withAnimation(Self.spring) { expansion = 1 }
                }
            }
    }

    static var spring: Animation { .spring(duration: 0.42, bounce: 0.1) }
}

/// Places a full-screen view at `progress` between a small frame and the screen: clipped to the frame in between,
/// its content scaled with the frame's width, faded out over the last part of the way into the bar.
private struct Expansion: ViewModifier, Animatable {
    var progress: CGFloat
    let from: CGRect
    let to: CGRect

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1)
        let rect = CGRect(x: from.minX + (to.minX - from.minX) * p, y: from.minY + (to.minY - from.minY) * p,
                          width: from.width + (to.width - from.width) * p, height: from.height + (to.height - from.height) * p)
        let scale = rect.width / max(to.width, 1)
        let corner = 26 + (55 - 26) * p
        return content
            .scaleEffect(scale)
            .frame(width: rect.width, height: rect.height)
            // Whole, the player is not clipped: its black background covers the status bar and the home indicator.
            .clipShape(CardOrAll(cornerRadius: corner, isWhole: p >= 0.999))
            .position(x: rect.midX, y: rect.midY)
            .opacity(min(1, p * 4))
    }
}

/// The card's rounded frame on the way, nothing cut once the player is whole.
private struct CardOrAll: Shape {
    let cornerRadius: CGFloat
    let isWhole: Bool

    func path(in rect: CGRect) -> Path {
        isWhole
            ? Path(rect.insetBy(dx: -2000, dy: -2000))
            : Path(roundedRect: rect, cornerRadius: cornerRadius, style: .continuous)
    }
}
