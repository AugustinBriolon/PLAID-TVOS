import AVFoundation
import MediaPlayer
import Observation
import UIKit

/// Lock screen, Control Center and AirPlay (ADR 0060): tells iOS what Plaid plays, takes its play/pause/±10 s/scrub
/// buttons, and keeps the sound going when the phone locks (the picture stops there: `setVideoHidden`).
@MainActor
final class NowPlaying {
    private let controller: PlayerController
    private var commandTargets: [(MPRemoteCommand, Any)] = []
    private var observers: [NSObjectProtocol] = []
    private var artwork: MPMediaItemArtwork?
    private var artworkURL: URL?

    init(controller: PlayerController) {
        self.controller = controller
        let session = AVAudioSession.sharedInstance()
        // `longFormVideo` lists the Apple TVs first in the AirPlay menu, as a video app's should.
        try? session.setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
        try? session.setActive(true)
        registerCommands()
        followEngine()
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.backgroundChanged(true) }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.backgroundChanged(false) }
            },
            center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
                let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                    .flatMap(AVAudioSession.RouteChangeReason.init)
                MainActor.assumeIsolated { if reason == .oldDeviceUnavailable { self?.pause() } }
            },
            center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo
                let type = (info?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
                let options = AVAudioSession.InterruptionOptions(rawValue: info?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                MainActor.assumeIsolated { self?.interrupted(began: type == .began, resume: options.contains(.shouldResume)) }
            },
        ]
    }

    /// Headphones unplugged or a Bluetooth headset gone: pause rather than play on the speaker (HIG, Playing audio).
    private func pause() {
        controller.engine.pause()
        update()
    }

    /// A call or an alarm took the sound: pause with it, and resume after only when iOS says so and the viewer had not
    /// paused before (`wasPlaying`).
    private var wasPlaying = false

    private func interrupted(began: Bool, resume: Bool) {
        if began {
            wasPlaying = controller.engine.phase == .playing
            pause()
        } else {
            try? AVAudioSession.sharedInstance().setActive(true)
            if resume, wasPlaying { controller.engine.play() }
            wasPlaying = false
            update()
        }
    }

    /// How long the picture keeps being decoded in the background: back within that time, it is there at once and
    /// the sound never stops (measured on an iPhone 16 Pro: 0.13 s, against 2 to 10 s for a track turned back on).
    /// libVLC's video output stops drawing by itself while the app is not active. After that the track is turned
    /// off, so a film left playing in a pocket does not decode pictures for hours.
    private static var backgroundVideoGrace: Duration {
        #if DEBUG
        // `PLAID_DEBUG_BACKGROUND_VIDEO_GRACE=5`: seconds, to test the track turned off without waiting.
        if let seconds = ProcessInfo.processInfo.environment["PLAID_DEBUG_BACKGROUND_VIDEO_GRACE"].flatMap(Int.init) {
            return .seconds(seconds)
        }
        #endif
        return .seconds(180)
    }

    private var videoOff: Task<Void, Never>?

    /// The video on the AirPlay screen keeps playing in the background whatever the time, and so does a Chromecast's:
    /// its picture is libVLC's video track.
    private func backgroundChanged(_ inBackground: Bool) {
        self.inBackground = inBackground
        pictureNeedChanged()
    }

    private var inBackground = false
    /// The player is reduced to the bar above the tabs: nobody sees the picture, as in the background.
    var isReduced = false {
        didSet { if isReduced != oldValue { pictureNeedChanged() } }
    }

    private func pictureNeedChanged() {
        videoOff?.cancel()
        guard inBackground || isReduced, !ExternalDisplay.shared.isActive, !controller.engine.isCasting else {
            return controller.engine.setVideoHidden(false)
        }
        videoOff = Task { [weak self] in
            try? await Task.sleep(for: Self.backgroundVideoGrace)
            // The Picture in Picture window still shows the film.
            guard !Task.isCancelled, self?.controller.engine.isInPictureInPicture == false else { return }
            self?.controller.engine.setVideoHidden(true)
        }
    }

    private var hasEnded = false

    /// iOS runs the lock screen's clock from the rate: a refresh on each change and every 5 s keeps it right. Followed
    /// here rather than from the player's view, whose updates wait while the app is in the background or minimized.
    private func followEngine() {
        guard !hasEnded else { return }
        let engine = controller.engine
        withObservationTracking {
            _ = (engine.phase, engine.currentTime)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                // The clock moves several times a second: iOS is told on a change of state or of 5 s step only.
                let shown = "\(engine.phase) \(Int(engine.currentTime / 5))"
                if shown != self.lastShown {
                    self.lastShown = shown
                    self.update()
                }
                self.followEngine()
            }
        }
    }

    private var lastShown = ""

    func update() {
        guard !hasEnded else { return }
        let engine = controller.engine
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: controller.session?.item.name ?? "Plaid",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: engine.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: engine.phase == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        if let subtitle = controller.session?.subtitle { info[MPMediaItemPropertyArtist] = subtitle }
        if engine.duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = engine.duration }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        loadPosterIfNeeded()
    }

    /// The title's poster, once per title, through the app's image cache (usually already loaded by the detail page).
    private func loadPosterIfNeeded() {
        guard let url = controller.session?.item.posterURL, url != artworkURL else { return }
        artworkURL = url
        Task {
            guard let image = await ImagePipeline.shared.image(for: url, maxPixel: 600), artworkURL == url else { return }
            artwork = Self.artwork(image)
            update()
        }
    }

    /// Outside the main actor: iOS asks for the image from a background queue.
    private nonisolated static func artwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }

    func end() {
        hasEnded = true
        for (command, target) in commandTargets { command.removeTarget(target) }
        commandTargets = []
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        videoOff?.cancel()
        controller.engine.setVideoHidden(false)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func registerCommands() {
        let commands = MPRemoteCommandCenter.shared()
        let engine = controller.engine
        commands.skipForwardCommand.preferredIntervals = [10]
        commands.skipBackwardCommand.preferredIntervals = [10]
        add(commands.playCommand) { _ in engine.play() }
        // During a cast the keep-alive sound plays on, and iOS draws Control Center's button from the app's sound,
        // not from the rate: it shows « pause » and sends pause even when the TV is paused (two pauses in a row in a
        // tester's report, 2026-12-18). A pause while paused is the viewer asking to play. Not with headphones on the
        // phone: taking AirPods off sends a pause too, and would start the paused film again on the TV.
        add(commands.pauseCommand) { _ in
            engine.isCasting && engine.phase == .paused && !Self.listensOnHeadphones ? engine.play() : engine.pause()
        }
        add(commands.togglePlayPauseCommand) { _ in engine.togglePlayPause() }
        add(commands.skipForwardCommand) { _ in engine.seek(to: engine.currentTime + 10) }
        add(commands.skipBackwardCommand) { _ in engine.seek(to: engine.currentTime - 10) }
        add(commands.changePlaybackPositionCommand) { event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return }
            engine.seek(to: event.positionTime)
        }
    }

    private static var listensOnHeadphones: Bool {
        let headphones: Set<AVAudioSession.Port> = [.bluetoothA2DP, .bluetoothLE, .bluetoothHFP, .headphones]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { headphones.contains($0.portType) }
    }

    private func add(_ command: MPRemoteCommand, _ action: @escaping @MainActor (MPRemoteCommandEvent) -> Void) {
        let target = command.addTarget { [weak self] event in
            MainActor.assumeIsolated {
                action(event)
                self?.update()
            }
            return .success
        }
        commandTargets.append((command, target))
    }
}
