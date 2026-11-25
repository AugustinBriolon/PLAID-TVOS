import SwiftUI
import UIKit

/// Whether the page's navigation transition is still running: opening, closing, or a close caught back by a tap.
///
/// A tap during the zoom back to a poster lands on the closing page at full size (iOS hit-tests it there and can
/// catch it back), so « Lecture » or « Bande-annonce » fired for a page the viewer had just left. SwiftUI's
/// `isPresented` turns false too late to tell; the view controller's transition coordinator does not.
@MainActor
final class TransitionGuard {
    fileprivate weak var anchor: UIView?

    var isTransitioning: Bool {
        guard let anchor, anchor.window != nil else { return true }
        var responder: UIResponder? = anchor
        while let current = responder {
            if let controller = current as? UIViewController {
                return controller.transitionCoordinator != nil || controller.navigationController?.transitionCoordinator != nil
            }
            responder = current.next
        }
        return false
    }

    /// Runs `action` only once the page is settled; a tap that arrives mid-transition does nothing.
    func run(_ action: () -> Void) {
        guard !isTransitioning else { return }
        action()
    }
}

/// An invisible view that lets a `TransitionGuard` find the page's view controller.
struct TransitionGuardAnchor: UIViewRepresentable {
    let guardian: TransitionGuard

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        guardian.anchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}
