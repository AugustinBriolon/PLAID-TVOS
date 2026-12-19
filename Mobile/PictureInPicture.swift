import AVKit
import CoreMedia

/// The system Picture in Picture window over libVLC's pictures (`VLCFrameSink`, ADR 0094). The film never changes
/// player: the window takes the layer the app already draws, so it opens at once, by itself when the viewer leaves
/// the app while the film plays or from the player's button, and coming back needs no loading. Its play, pause and
/// skip buttons drive the engine.
@MainActor
final class PictureInPicture: NSObject {
    private let engine: VLCPlayerEngine
    private let controller: AVPictureInPictureController
    /// The window's progress bar reads the layer's clock: it is kept on the engine's.
    private let timebase: CMTimebase
    private var clock: Task<Void, Never>?
    private var wasPlaying: Bool?
    /// The viewer tapped « back to the app » in the window, rather than closing it.
    private var restores = false

    /// Off while the player is reduced to the mini player: leaving the app then keeps the sound only, as a music app does.
    var startsByItself = true

    /// AirPlay takes the sound or the picture now: read from the live route, not from `ExternalDisplay.soundName`,
    /// which follows route changes a moment late (the window opened over an AirPlay film, owner, 2026-12-19).
    @MainActor static var airPlayIsOn: Bool {
        ExternalDisplay.shared.isActive || UIScreen.screens.count > 1
            || AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
    }

    static var isSupported: Bool { AVPictureInPictureController.isPictureInPictureSupported() }

    init?(engine: VLCPlayerEngine) {
        var timebase: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: nil, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &timebase)
        guard Self.isSupported, let timebase else { return nil }
        self.engine = engine
        self.timebase = timebase
        let layer = engine.frameSink.displayLayer
        layer.controlTimebase = timebase
        let playback = PlaybackDelegate()
        source = .init(sampleBufferDisplayLayer: layer, playbackDelegate: playback)
        controller = AVPictureInPictureController(contentSource: source)
        super.init()
        playback.owner = self
        self.playback = playback
        controller.delegate = self
        // Once more as the viewer leaves the app: the clock's last tick may be half a second old.
        resignObserver = NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sync() }
        }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                self?.sync()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private var resignObserver: NSObjectProtocol?
    /// What the window shows; taken off the controller while the film plays elsewhere (`sync`).
    private let source: AVPictureInPictureController.ContentSource

    /// The content source keeps its delegate weakly.
    private var playback: PlaybackDelegate?

    func start() { controller.startPictureInPicture() }

    /// The player closes: the window goes with it.
    func end() {
        clock?.cancel()
        resignObserver.map(NotificationCenter.default.removeObserver)
        resignObserver = nil
        if controller.isPictureInPictureActive { controller.stopPictureInPicture() }
        engine.frameSink.displayLayer.controlTimebase = nil
        engine.isInPictureInPicture = false
    }

    private func sync() {
        let playing = engine.phase == .playing
        CMTimebaseSetTime(timebase, time: CMTime(seconds: engine.currentTime, preferredTimescale: 600))
        CMTimebaseSetRate(timebase, rate: playing ? 1 : 0)
        // Leaving the app opens the window only for a film watched on this screen: not reduced to the bar, and not
        // while AirPlay takes the sound or the picture (an Apple TV, 2026-12-19: the window opened by itself there).
        let possible = engine.offersPictureInPicture && !Self.airPlayIsOn
        let automatic = possible && startsByItself
        if controller.canStartPictureInPictureAutomaticallyFromInline != automatic {
            controller.canStartPictureInPictureAutomaticallyFromInline = automatic
        }
        // Turned off, the automatic start still opened the window over an AirPlay film on the owner's iPhone
        // (2026-12-19): with no content while the film plays elsewhere, iOS has nothing to put in a window.
        if !possible, controller.contentSource != nil, !controller.isPictureInPictureActive {
            controller.contentSource = nil
            CastDiagnostics.shared.note("picture in picture off: the film plays elsewhere")
        } else if possible, controller.contentSource == nil {
            controller.contentSource = source
        }
        if playing != wasPlaying {
            wasPlaying = playing
            controller.invalidatePlaybackState()
        }
    }

    fileprivate var timeRange: CMTimeRange {
        engine.duration > 0
            ? CMTimeRange(start: .zero, duration: CMTime(seconds: engine.duration, preferredTimescale: 600))
            : CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity)
    }

    fileprivate var isPaused: Bool { engine.phase != .playing }

    fileprivate func setPlaying(_ playing: Bool) {
        playing ? engine.play() : engine.pause()
        sync()
    }

    fileprivate func skip(by seconds: Double) {
        engine.seek(to: min(max(0, engine.currentTime + seconds), max(engine.duration - 1, 0)))
    }
}

extension PictureInPicture: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            restores = false
            engine.isInPictureInPicture = true
        }
    }

    nonisolated func pictureInPictureController(_ controller: AVPictureInPictureController,
                                                restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completion: @escaping (Bool) -> Void) {
        // The player stays open under the window: nothing to rebuild.
        MainActor.assumeIsolated { restores = true }
        completion(true)
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            engine.isInPictureInPicture = false
            // Closed rather than brought back: nobody watches, the film waits where it was.
            if !restores { engine.pause() }
        }
    }
}

/// What the window asks of a player that is not AVPlayer.
private final class PlaybackDelegate: NSObject, AVPictureInPictureSampleBufferPlaybackDelegate {
    @MainActor weak var owner: PictureInPicture?

    func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {
        MainActor.assumeIsolated { owner?.setPlaying(playing) }
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        MainActor.assumeIsolated { owner?.timeRange ?? CMTimeRange(start: .negativeInfinity, duration: .positiveInfinity) }
    }

    func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool {
        MainActor.assumeIsolated { owner?.isPaused ?? true }
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

    func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime,
                                    completion completionHandler: @escaping () -> Void) {
        MainActor.assumeIsolated { owner?.skip(by: skipInterval.seconds) }
        completionHandler()
    }
}
