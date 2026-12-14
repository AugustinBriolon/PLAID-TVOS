import AVKit
import UIKit

/// Picture in Picture for the iPhone and iPad player (ADR 0094). libVLC draws into a view the system window cannot
/// take, so the film first goes to Apple's player through the phone's own HLS conversion
/// (`VLCPlayerEngine.beginPictureInPicture`); the window opens once that stream plays, a few seconds later. Leaving
/// the window gives the film back to libVLC at the same second.
@MainActor
final class PictureInPicture: NSObject {
    /// Shows Apple's player in the app while the window opens, and is the layer the window takes its picture from.
    let view = PlayerLayerView()
    private let engine: VLCPlayerEngine
    private var controller: AVPictureInPictureController?
    private var possible: NSKeyValueObservation?
    private var deadline: Task<Void, Never>?
    /// The viewer tapped « back to the app » in the window, rather than closing it.
    private var restores = false

    /// A conversion that has not played after this long will not: the film stays in the app.
    private static let openingTimeout: Duration = .seconds(25)

    static var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    init(engine: VLCPlayerEngine) {
        self.engine = engine
        super.init()
    }

    func start() {
        guard controller == nil else { return }
        engine.beginPictureInPicture()
        guard let player = engine.pictureInPicturePlayer,
              let controller = AVPictureInPictureController(playerLayer: view.playerLayer) else { return giveUp() }
        view.playerLayer.player = player
        controller.delegate = self
        self.controller = controller
        restores = false
        possible = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
            guard controller.isPictureInPicturePossible else { return }
            Task { @MainActor in self?.openWindow() }
        }
        deadline = Task { [weak self] in
            try? await Task.sleep(for: Self.openingTimeout)
            guard !Task.isCancelled, self?.controller?.isPictureInPictureActive == false else { return }
            self?.giveUp()
        }
    }

    /// The film left Apple's player another way (another film, the player closed, the stream failed): the window
    /// closes with it.
    func engineLeft() {
        guard controller != nil else { return }
        if controller?.isPictureInPictureActive == true { controller?.stopPictureInPicture() }
        tearDown()
    }

    private func openWindow() {
        guard let controller, !controller.isPictureInPictureActive else { return }
        possible = nil
        controller.startPictureInPicture()
    }

    private func giveUp() {
        tearDown()
        engine.endPictureInPicture(keepsPlaying: true)
    }

    private func tearDown() {
        deadline?.cancel()
        (deadline, possible, controller) = (nil, nil, nil)
        view.playerLayer.player = nil
    }
}

extension PictureInPicture: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { deadline?.cancel() }
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                failedToStartPictureInPictureWithError error: any Error) {
        MainActor.assumeIsolated { giveUp() }
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void) {
        // The player stays open under the window: nothing to rebuild.
        MainActor.assumeIsolated { restores = true }
        completion(true)
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            guard self.controller === controller else { return }
            let keepsPlaying = restores
            tearDown()
            engine.endPictureInPicture(keepsPlaying: keepsPlaying)
        }
    }
}

/// A view whose layer is an `AVPlayerLayer`, the kind the Picture in Picture window takes.
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        playerLayer.videoGravity = .resizeAspect
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
