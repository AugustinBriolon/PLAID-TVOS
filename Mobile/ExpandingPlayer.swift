import SwiftUI

/// Where the player comes from and goes back to.
/// The card a film was started from: its frame in global coordinates, and its picture, which the player shows where
/// the film's picture will be until the film plays (`MobilePlayerHost.poster`), so the card itself seems to open.
struct PlayerLaunch: Equatable {
    let frame: CGRect
    let artwork: URL?
}

enum PlayerAnchor: Equatable {
    /// The « lecture en cours » bar: reduced, the player shrinks into it, as the Music app's does.
    case bar
    /// A tapped card: the player grows out of it.
    case card(PlayerLaunch)
    /// Below the screen: closed, the player slides down off the page under it, as a sheet does. Not into the bar,
    /// which leaves with the film.
    case below
}

/// The player laid over the tabs, growing out of its anchor and going back to it (`PlayerAnchor`).
/// A swipe down follows the finger toward the bar and reduces it past a quarter of the screen (or a flick).
///
/// Not a full-screen cover: iOS takes the screen under a cover away while it is up, so the bar was not there when the
/// cover's zoom looked for it, and the player shrank into the middle of the screen (screen recordings, 2026-12-19).
struct ExpandingPlayer<Content: View>: View {
    /// 0: in the bar; 1: the whole screen.
    @Binding var expansion: CGFloat
    let anchor: PlayerAnchor
    /// The bar's frame on screen; zero when it is not laid out yet.
    let barFrame: CGRect
    /// The viewer swiped the player down far enough.
    let onSwipeDown: () -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Set once a drag is known to go down rather than across, as on the time bar.
    @State private var isDraggingDown = false

    var body: some View {
        // Laid out once, in its final place in the safe area, then only drawn smaller and elsewhere, over a black
        // the size of the screen. Grown to the safe area, the band behind the Dynamic Island stayed on the page
        // under it and turned black at the last frame (screen recordings, 2026-12-19).
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            let screen = CGRect(x: -insets.leading, y: -insets.top,
                                width: geometry.size.width + insets.leading + insets.trailing,
                                height: geometry.size.height + insets.top + insets.bottom)
            content()
                .frame(width: geometry.size.width, height: geometry.size.height)
                // The player's own black goes past the safe area only while it touches its edges: not on the way.
                .background {
                    Color.black.frame(width: screen.width, height: screen.height)
                        .position(x: screen.midX, y: screen.midY)
                }
                .modifier(Expansion(progress: expansion,
                                    from: reduceMotion ? screen : startRect(in: screen, origin: geometry.frame(in: .global).origin),
                                    to: screen,
                                    fromCorner: launch != nil ? Theme.Radius.badge : 26,
                                    // Out of a card, the film's picture, 16:9 in the middle of the player, is as
                                    // wide as the card at the start: the card's own picture, in the card's place.
                                    widthAtStart: launch != nil ? min(screen.width, screen.height * 16 / 9) : screen.width,
                                    // Into the bar, it fades at the end, where it becomes it. Nowhere else: a
                                    // sheet that slides off does not fade, nor does a card that opens.
                                    fadeSpan: anchor == .bar ? 0.25 : 0.001,
                                    size: geometry.size))
                .simultaneousGesture(swipeDown(height: screen.height))
                // Going away (its target is the bar or below the screen), it lets touches through to the page it
                // uncovers: a « Précédent » tapped during the slide hit the leaving player, and the next tap landed
                // on another title. A finger dragging it keeps it, the target then being in between.
                .allowsHitTesting(expansion > 0)
        }
    }

    private var launch: PlayerLaunch? {
        if case .card(let launch) = anchor { launch } else { nil }
    }

    /// The anchor in this view's coordinates; a bar-sized place above the tab bar before the bar is laid out.
    private func startRect(in screen: CGRect, origin: CGPoint) -> CGRect {
        switch anchor {
        case .card(let launch): return launch.frame.offsetBy(dx: -origin.x, dy: -origin.y)
        case .below: return screen.offsetBy(dx: 0, dy: screen.height)
        case .bar: break
        }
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

    /// Critically damped: a bounce took the player past the whole screen and back, so its rounded corners and its
    /// clipping came and went over the last frames (`scripts/perf/motion.py`, 2026-12-19).
    static var spring: Animation { .spring(duration: 0.42, bounce: 0) }
}

/// Draws a view laid out over the screen at `progress` between a small frame and the screen: clipped to the frame
/// in between, scaled toward the frame's width, faded out over the last part of the way into the bar.
private struct Expansion: ViewModifier, Animatable {
    var progress: CGFloat
    let from: CGRect
    let to: CGRect
    let fromCorner: CGFloat
    /// The width of the content that fills the small frame's width at the start.
    let widthAtStart: CGFloat
    let fadeSpan: CGFloat
    /// The view's own size: the safe area, `to` being the whole screen around it.
    let size: CGSize

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1)
        #if DEBUG
        MotionProbe.note(progress)
        #endif
        let rect = CGRect(x: from.minX + (to.minX - from.minX) * p, y: from.minY + (to.minY - from.minY) * p,
                          width: from.width + (to.width - from.width) * p, height: from.height + (to.height - from.height) * p)
        let startScale = from.width / max(widthAtStart, 1)
        let scale = startScale + (1 - startScale) * p
        let corner = fromCorner + (55 - fromCorner) * p
        return content
            .opacity(min(1, p / fadeSpan))
            // Whole, the player is not clipped.
            .clipShape(CardOrAll(card: CGRect(x: to.midX - rect.width / scale / 2, y: to.midY - rect.height / scale / 2,
                                              width: rect.width / scale, height: rect.height / scale),
                                 cornerRadius: corner / scale, isWhole: p >= 0.999))
            .scaleEffect(scale, anchor: UnitPoint(x: to.midX / max(size.width, 1), y: to.midY / max(size.height, 1)))
            .offset(x: rect.midX - to.midX, y: rect.midY - to.midY)
    }
}

#if DEBUG
/// `PLAID_DEBUG_MOTION`: logs the player's progress at every drawn frame, so a recording can count reversals and
/// skipped frames (`scripts/perf/motion.py`).
enum MotionProbe {
    private static let isOn = ProcessInfo.processInfo.environment["PLAID_DEBUG_MOTION"] != nil

    static func note(_ progress: CGFloat) {
        guard isOn else { return }
        NSLog("plaid-motion %.4f %.5f", CACurrentMediaTime(), progress)
    }

    /// Work that may hold the main thread, timed against the frames.
    static func mark<T>(_ label: String, _ work: () -> T) -> T {
        guard isOn else { return work() }
        let start = CACurrentMediaTime()
        defer { NSLog("plaid-mark %.4f %.1fms %@", start, 1000 * (CACurrentMediaTime() - start), label) }
        return work()
    }
}
#endif

/// The card's rounded frame on the way, in the view's own coordinates; nothing cut once the player is whole.
private struct CardOrAll: Shape {
    let card: CGRect
    let cornerRadius: CGFloat
    let isWhole: Bool

    func path(in rect: CGRect) -> Path {
        isWhole
            ? Path(rect.insetBy(dx: -2000, dy: -2000))
            : Path(roundedRect: card, cornerRadius: cornerRadius, style: .continuous)
    }
}
