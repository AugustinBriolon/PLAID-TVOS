import AVFoundation

/// Plays a film on an AirPlay screen as real video (not mirroring): the phone converts it (`AirPlayVideoSession`)
/// and an Apple player, the only kind AirPlay takes video from, hands the stream to the TV. `VLCPlayerEngine` drives
/// it and shows its clock.
@MainActor
final class AirPlayVideoPlayback {
    enum State { case starting, playing, paused, ended, failed }

    private(set) var state: State = .starting
    /// Called about twice a second, and whenever the state changes.
    var onChange: (() -> Void)?

    private let source: URL
    private let player = AVPlayer()
    private var session: AirPlayVideoSession?
    /// Where in the film the current conversion started.
    private var startedAt = 0.0
    private var wantsToPlay = true
    /// Counts the conversions asked for: one that ends starting after a newer one was asked is dropped.
    private var attempt = 0
    private var readySince: Date?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    /// How long the TV may take to pick the picture up before this gives up (a speaker never does).
    private static let externalPlaybackDelay: TimeInterval = 8

    init(source: URL) {
        self.source = source
        player.allowsExternalPlayback = true
        // Mirroring is on: the film still goes to the TV as video, in place of the mirrored phone screen.
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.itemEnded(note.object as? AVPlayerItem) }
        }
    }

    /// Where the film is, in seconds from its start.
    var filmTime: Double {
        guard let item = player.currentItem, item.status == .readyToPlay else { return startedAt }
        let start = item.seekableTimeRanges.first?.timeRangeValue.start.seconds ?? 0
        let elapsed = player.currentTime().seconds - start
        return startedAt + (elapsed.isFinite ? max(elapsed, 0) : 0)
    }

    /// Converts from `seconds` with that sound track and plays the result; replaces a conversion under way.
    func start(at seconds: Double, audioTrack: Int32?) {
        attempt += 1
        let mine = attempt
        startedAt = seconds
        readySince = nil
        set(.starting)
        session?.stop()
        session = nil
        Task {
            do {
                let started = try await AirPlayVideoSession.start(source: source, at: seconds, audioTrack: audioTrack)
                guard mine == attempt else { return started.stop() }
                session = started
                player.replaceCurrentItem(with: AVPlayerItem(url: started.playlist))
                if wantsToPlay { player.play() }
            } catch {
                if mine == attempt { set(.failed) }
            }
        }
    }

    func play() {
        wantsToPlay = true
        player.play()
        refresh()
    }

    func pause() {
        wantsToPlay = false
        player.pause()
        refresh()
    }

    /// A short jump stays in what is already converted; a long one converts again from there.
    func seek(to seconds: Double, audioTrack: Int32?) {
        guard HLSWindow.Limits().keeps(seconds, playingAt: filmTime), let item = player.currentItem, item.status == .readyToPlay else {
            return start(at: seconds, audioTrack: audioTrack)
        }
        let start = item.seekableTimeRanges.first?.timeRangeValue.start.seconds ?? 0
        player.seek(to: CMTime(seconds: start + seconds - startedAt, preferredTimescale: 600))
    }

    func stop() {
        attempt += 1
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        (timeObserver, endObserver) = (nil, nil)
        player.replaceCurrentItem(with: nil)
        session?.stop()
        session = nil
    }

    private func refresh() {
        guard state != .ended, state != .failed, let item = player.currentItem else { return }
        guard item.status != .failed else { return set(.failed) }
        guard item.status == .readyToPlay else { return }
        readySince = readySince ?? Date()
        // A speaker, or a TV that refuses the stream: no picture anywhere, so give the film back to the phone.
        if !player.isExternalPlaybackActive, Date().timeIntervalSince(readySince ?? Date()) > Self.externalPlaybackDelay {
            return set(.failed)
        }
        set(wantsToPlay ? .playing : .paused)
    }

    #if DEBUG
    /// What the Apple player says of the picture, for the engine's debug log.
    var debugSummary: String {
        let size = player.currentItem?.presentationSize ?? .zero
        let tracks = player.currentItem?.tracks.map { "\($0.assetTrack?.mediaType.rawValue ?? "?"):\($0.isEnabled)" } ?? []
        return "external \(player.isExternalPlaybackActive) size \(Int(size.width))x\(Int(size.height)) tracks \(tracks) error \(player.currentItem?.error?.localizedDescription ?? "-")"
    }
    #endif

    private func itemEnded(_ item: AVPlayerItem?) {
        if let item, item === player.currentItem { set(.ended) }
    }

    private func set(_ newState: State) {
        state = newState
        onChange?()
    }
}
