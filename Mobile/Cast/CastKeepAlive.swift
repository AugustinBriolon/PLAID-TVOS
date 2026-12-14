import AVFoundation

/// Keeps Plaid running while a Chromecast reads the film from this iPhone (ADR 0060). Nothing plays on the phone
/// during a cast, and iOS suspends an app of the `audio` background mode that plays nothing: a tester's TV lost the
/// film 24 s after the phone locked. A silent loop on the phone's own output is that sound.
@MainActor
final class CastKeepAlive {
    private var player: AVAudioPlayer?
    private var interruption: NSObjectProtocol?

    func set(active: Bool) {
        guard active != (player != nil) else { return }
        guard active else {
            player?.stop()
            player = nil
            interruption.map(NotificationCenter.default.removeObserver)
            interruption = nil
            return
        }
        guard let player = try? AVAudioPlayer(data: SilentSound.wav(seconds: 1)) else {
            return CastDiagnostics.shared.note("keep-alive sound: no player")
        }
        player.numberOfLoops = -1
        CastDiagnostics.shared.note("keep-alive sound \(player.play() ? "on" : "refused")")
        self.player = player
        // A call stops the loop for good: without a new start the next lock loses the film.
        interruption = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            MainActor.assumeIsolated { if type == .ended { self?.player?.play() } }
        }
    }
}
