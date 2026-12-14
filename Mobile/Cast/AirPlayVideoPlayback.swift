import AVFoundation

/// A film playing on a TV from the phone's HLS stream, with the TV's own clock: what `VLCPlayerEngine` drives once
/// libVLC has handed the film over (`AirPlayVideoPlayback`, `ChromecastPlayback`).
@MainActor
protocol RemoteVideoPlayback: AnyObject {
    var state: AirPlayVideoPlayback.State { get }
    var failure: AirPlayVideoFailure? { get }
    /// Where the film is, in seconds from its start.
    var filmTime: Double { get }
    /// What the TV's player says, for the cast diagnostic.
    var summary: String { get }
    var onChange: (() -> Void)? { get set }
    func start(at seconds: Double, audioTrack: Int32?)
    func play()
    func pause()
    func seek(to seconds: Double, audioTrack: Int32?)
    func stop()
}

/// Plays a film on an AirPlay screen as real video (not mirroring): the phone converts it (`AirPlayVideoSession`)
/// and an Apple player, the only kind AirPlay takes video from, hands the stream to the TV. `VLCPlayerEngine` drives
/// it and shows its clock.
@MainActor
final class AirPlayVideoPlayback: RemoteVideoPlayback {
    enum State { case starting, playing, paused, ended, failed }

    private(set) var state: State = .starting
    /// Why the state is `.failed`.
    private(set) var failure: AirPlayVideoFailure?
    /// Called about twice a second, and whenever the state changes.
    var onChange: (() -> Void)?

    private let source: URL
    /// The player the stream goes through: Picture in Picture draws its layer.
    let player = AVPlayer()
    /// The film plays here, in Picture in Picture (ADR 0094), not on a TV: no AirPlay and no TV to wait for.
    private let isOnThisDevice: Bool
    private var session: AirPlayVideoSession?
    /// The subtitles the TV shows, as chosen in the player; a change takes effect at the next `start`.
    var subtitle: AirPlaySubtitleChoice?
    /// The film's index, read once: how to cut it ahead on its keyframes and where its subtitle lines are; nil for a
    /// file that does not list them.
    private var index: MatroskaIndex?
    private var hasLookedForPlan = false
    /// The subtitle track made for `subtitle`, kept across the restarts a jump or a sound change asks for.
    private var subtitles: (choice: AirPlaySubtitleChoice, track: AirPlaySubtitles?)?
    /// The item whose subtitle track was turned on: once per stream.
    private weak var subtitledItem: AVPlayerItem?
    /// The film time of the stream's zero: 0 for a whole-film stream, else where its conversion started.
    private var timeBase = 0.0
    /// The position shown while a stream is being readied.
    private var heldPosition = 0.0
    private var wantsToPlay = true
    /// Counts the conversions asked for: one that ends starting after a newer one was asked is dropped.
    private var attempt = 0
    private var readySince: Date?
    /// The TV took this stream's picture at least once.
    private var hasBeenExternal = false
    /// A stream was asked for and is not on the player yet: the one still there is the old position.
    private var isStarting = true
    private var pending: Task<Void, Never>?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    /// The time observer stays silent on a stream the player refuses at once: its status says so.
    private var statusObserver: NSKeyValueObservation?

    /// How long the TV may take to pick the picture up before this gives up (a speaker never does).
    private static let externalPlaybackDelay: TimeInterval = 8
    /// How long a TV gets to follow a jump before the film is sent again from there: a Samsung TV ignores the jumps
    /// a phone asks for, and only takes a position when a stream starts.
    private static let seekDelay: Duration = .milliseconds(2500)

    init(source: URL, onThisDevice: Bool = false) {
        self.source = source
        isOnThisDevice = onThisDevice
        player.allowsExternalPlayback = !onThisDevice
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
        guard !isStarting, let item = player.currentItem, item.status == .readyToPlay else { return heldPosition }
        let elapsed = player.currentTime().seconds - streamStart(of: item)
        return timeBase + (elapsed.isFinite ? max(elapsed, 0) : 0)
    }

    /// Converts around `seconds` with that sound track and plays from there; replaces a conversion under way.
    func start(at seconds: Double, audioTrack: Int32?) {
        pending?.cancel()
        hold(at: seconds)
        attempt += 1
        let mine = attempt
        session?.stop()
        session = nil
        Task {
            do {
                if !hasLookedForPlan {
                    (index, hasLookedForPlan) = (await MatroskaIndexLoader.index(for: source), true)
                    #if DEBUG
                    let longest = index?.plan.segments.map(\.duration).max() ?? 0
                    FileHandle.standardError.write(Data("AIRPLAYVIDEO plan: \(index?.plan.segments.count ?? 0) segments, longest \(Int(longest)) s\n".utf8))
                    #endif
                }
                guard mine == attempt else { return }
                let track = await subtitleTrack()
                guard mine == attempt else { return }
                // The phone's own player reads the stream on the loopback: it works without Wi-Fi.
                let started = try await AirPlayVideoSession.start(source: source, at: seconds, audioTrack: audioTrack,
                                                                  plan: index?.plan, subtitles: track,
                                                                  host: isOnThisDevice ? "127.0.0.1" : nil)
                guard mine == attempt else { return started.stop() }
                session = started
                timeBase = started.isWholeFilm ? 0 : seconds
                load(started, at: started.isWholeFilm ? seconds : nil)
            } catch {
                if mine == attempt { fail(.conversion(String(describing: error))) }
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

    func seek(to seconds: Double, audioTrack: Int32?) {
        guard let session, !isStarting, let item = player.currentItem, item.status == .readyToPlay else {
            return restartSoon(at: seconds, audioTrack: audioTrack)
        }
        if session.isWholeFilm {
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
            return reloadIfIgnored(session, at: seconds)
        }
        // A stream that grows from where it started: a short jump stays in what is converted, a long one converts
        // again from there.
        guard HLSWindow.Limits().keeps(seconds, playingAt: filmTime) else { return restartSoon(at: seconds, audioTrack: audioTrack) }
        player.seek(to: CMTime(seconds: streamStart(of: item) + seconds - timeBase, preferredTimescale: 600))
    }

    func stop() {
        pending?.cancel()
        attempt += 1
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        (timeObserver, endObserver, statusObserver) = (nil, nil, nil)
        player.replaceCurrentItem(with: nil)
        session?.stop()
        session = nil
    }

    /// Puts the session's stream on the player; `position` is where a whole-film stream starts playing.
    private func load(_ session: AirPlayVideoSession, at position: Double?) {
        session.setStart(position)
        let item = AVPlayerItem(url: session.playlist)
        if let position { item.seek(to: CMTime(seconds: position, preferredTimescale: 600), completionHandler: nil) }
        player.replaceCurrentItem(with: item)
        statusObserver = item.observe(\.status) { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        isStarting = false
        readySince = nil
        hasBeenExternal = false
        if wantsToPlay { player.play() }
    }

    /// Once the finger has settled: dragging the bar asks for a position many times a second.
    private func restartSoon(at seconds: Double, audioTrack: Int32?) {
        hold(at: seconds)
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { start(at: seconds, audioTrack: audioTrack) }
        }
    }

    private func reloadIfIgnored(_ session: AirPlayVideoSession, at seconds: Double) {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: Self.seekDelay)
            // Followed: the film is at the target, plus what it played since.
            guard !Task.isCancelled, session === self.session, !(-2...8).contains(filmTime - seconds) else { return }
            hold(at: seconds)
            load(session, at: seconds)
        }
    }

    /// Freezes the TV on its current picture and shows `seconds` as the position while the stream gets there.
    /// The old stream stays on the player, paused: taking it off would end the AirPlay session on the TV.
    private func hold(at seconds: Double) {
        isStarting = true
        heldPosition = seconds
        readySince = nil
        player.pause()
        set(.starting)
    }

    /// The subtitle track for the current choice, read from the film or the extension's file once per choice.
    private func subtitleTrack() async -> AirPlaySubtitles? {
        guard let subtitle, let index else { return nil }
        if let subtitles, subtitles.choice == subtitle { return subtitles.track }
        let track = await AirPlaySubtitles.make(subtitle, source: source, index: index)
        subtitles = (subtitle, track)
        return track
    }

    /// Turns the stream's subtitle track on: marked as the default one, but a player follows the viewer's caption
    /// settings unless told.
    private func showSubtitles(on item: AVPlayerItem) {
        guard subtitledItem !== item, subtitles?.track != nil, subtitles?.choice == subtitle else { return }
        subtitledItem = item
        Task {
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible), let option = group.options.first else {
                return CastDiagnostics.shared.note("subtitles: the player lists no subtitle track")
            }
            item.select(option, in: group)
            CastDiagnostics.shared.note("subtitles: « \(option.displayName) » turned on")
        }
    }

    private func streamStart(of item: AVPlayerItem) -> Double {
        item.seekableTimeRanges.first?.timeRangeValue.start.seconds ?? 0
    }

    private func refresh() {
        guard !isStarting, state != .ended, state != .failed, let item = player.currentItem else { return }
        guard item.status != .failed else { return fail(.playerRefused(Self.describeError(of: item))) }
        guard item.status == .readyToPlay else { return }
        showSubtitles(on: item)
        readySince = readySince ?? Date()
        hasBeenExternal = hasBeenExternal || player.isExternalPlaybackActive
        // A speaker, or a TV that refuses the stream: no picture anywhere, so give the film back to the phone.
        // Only before the TV ever took it: a Samsung TV reports no external playback while paused, and a TV that
        // really leaves changes the sound route, which the player's view already follows.
        if !isOnThisDevice, !hasBeenExternal, Date().timeIntervalSince(readySince ?? Date()) > Self.externalPlaybackDelay {
            return fail(.pictureNotTaken(afterSeconds: Int(Self.externalPlaybackDelay)))
        }
        set(wantsToPlay ? .playing : .paused)
    }

    /// What the Apple player says of the stream, for the cast diagnostic.
    var summary: String {
        let error = player.currentItem.map(Self.describeError(of:)) ?? "-"
        return "external \(player.isExternalPlaybackActive) whole film \(session?.isWholeFilm == true) error \(error)"
    }

    /// The item's error with the address that failed and the errors under it, then the latest entry of its error log:
    /// a « host not found » from the TV names no host otherwise.
    private static func describeError(of item: AVPlayerItem) -> String {
        let error = (item.error as NSError?).map(describe) ?? "-"
        guard let event = item.errorLog()?.events.last else { return error }
        return "\(error); log \(event.errorDomain) \(event.errorStatusCode) \(event.errorComment ?? "") uri \(CastDiagnostics.redact(event.uri ?? "-"))"
    }

    /// « domain code text (url …) <- underlying … », source addresses cut to their domain like every cast line.
    static func describe(_ error: NSError) -> String {
        var text = "\(error.domain) \(error.code) \(error.localizedDescription)"
        let url = (error.userInfo[NSURLErrorFailingURLStringErrorKey] as? String)
            ?? (error.userInfo[NSURLErrorFailingURLErrorKey] as? URL)?.absoluteString
        if let url { text += " (url \(CastDiagnostics.redact(url)))" }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError { text += " <- " + describe(underlying) }
        return text
    }

    private func fail(_ failure: AirPlayVideoFailure) {
        self.failure = failure
        set(.failed)
    }

    private func itemEnded(_ item: AVPlayerItem?) {
        if let item, item === player.currentItem { set(.ended) }
    }

    private func set(_ newState: State) {
        state = newState
        onChange?()
    }
}
