import SwiftUI

/// Where the player comes from and goes back to.
/// The card a film was started from: its frame in global coordinates, and its picture, which the growing player shows
/// until it is whole, so the card itself seems to open.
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
        // Laid out in the safe area, so the player's buttons stay clear of the status bar; its black background
        // reaches the screen's edges by itself.
        GeometryReader { geometry in
            let screen = CGRect(origin: .zero, size: geometry.size)
            content()
                .frame(width: screen.width, height: screen.height)
                .modifier(Expansion(progress: expansion,
                                    from: reduceMotion ? screen : startRect(in: screen, origin: geometry.frame(in: .global).origin),
                                    to: screen,
                                    fromCorner: launch != nil ? Theme.Radius.badge : 26,
                                    // Sliding off, it fades the whole way, as a sheet that leaves; into the bar, only
                                    // at the end, where it becomes it. Out of a card, the card's picture covers it.
                                    fadeSpan: anchor == .below ? 1 : launch != nil ? 0.001 : 0.25,
                                    artwork: launch?.artwork))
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

/// Places a full-screen view at `progress` between a small frame and the screen: clipped to the frame in between,
/// its content scaled with the frame's width, faded out over the last part of the way into the bar.
private struct Expansion: ViewModifier, Animatable {
    var progress: CGFloat
    let from: CGRect
    let to: CGRect
    let fromCorner: CGFloat
    let fadeSpan: CGFloat
    let artwork: URL?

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
        let scale = rect.width / max(to.width, 1)
        let corner = fromCorner + (55 - fromCorner) * p
        return content
            .scaleEffect(scale)
            .frame(width: rect.width, height: rect.height)
            .opacity(min(1, p / fadeSpan))
            .overlay {
                // The card's picture, from the memory cache, so drawn from the first frame; gone once the player is
                // most of the way.
                if let artwork, p < 0.95 {
                    RemoteImage(url: artwork, maxPixel: 800, showsPlaceholder: false)
                        .frame(width: rect.width, height: rect.height)
                        .opacity(1 - min(1, max(0, (p - 0.35) / 0.55)))
                        .allowsHitTesting(false)
                }
            }
            // Whole, the player is not clipped: its black background covers the status bar and the home indicator.
            .clipShape(CardOrAll(cornerRadius: corner, isWhole: p >= 0.999))
            .position(x: rect.midX, y: rect.midY)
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
