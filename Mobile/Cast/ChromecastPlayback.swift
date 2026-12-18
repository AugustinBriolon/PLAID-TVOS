import Foundation
import Network

/// Plays a film on a Chromecast from the phone's whole-film HLS stream (`AirPlayVideoSession`), so the TV gets a film
/// with a length it can seek in. libVLC's own Chromecast output announces a live stream, which a TV and Google Home
/// show without a timeline (ADR 0060). Speaks the Cast protocol itself (`CastMessage`): no SDK.
@MainActor
final class ChromecastPlayback: RemoteVideoPlayback {
    private(set) var state: AirPlayVideoPlayback.State = .starting
    private(set) var failure: AirPlayVideoFailure?
    var onChange: (() -> Void)?
    /// The receiver played or paused this film at least once: a failure after that is the TV leaving, not a film it
    /// cannot play.
    private(set) var hasPlayed = false
    /// The TV's player stopped on an error within a few seconds of starting: the stream, not the TV leaving.
    private(set) var stoppedRightAfterStart = false
    /// The user agent the TV's player asks the stream with: it tells a Chromecast's generation.
    private(set) var receiverAgent: String?
    /// Stereo AAC, the one sound every Cast device takes: a real Philips (TPM171E, 2026-12-17) plays this stream in
    /// stereo and stops on an error with 5.1 AAC, AC-3 or E-AC-3, the rest being the same.
    private static let audioChannels = 2
    private var playingSince: Date?

    private let source: URL
    private let endpoint: NWEndpoint
    private let title: String?
    private let artwork: URL?
    private var connection: NWConnection?
    private var received = Data()
    private var session: AirPlayVideoSession?
    /// The film's index, read once: its keyframes for the whole-film playlist, and where its subtitle lines are.
    private var index: FilmIndex?
    private var hasLookedForPlan = false
    /// The subtitles the TV shows, as chosen in the player; a change takes effect at the next `start`.
    var subtitle: AirPlaySubtitleChoice?
    /// Set when the chosen subtitles cannot be read for the TV; the player's track panel says so.
    private(set) var subtitleNotice: String?
    /// The subtitle track made for `subtitle`, kept across the restarts a sound change asks for.
    private var subtitles: (choice: AirPlaySubtitleChoice, track: AirPlaySubtitles?)?
    /// This stream announces a subtitle track, which the TV shows only once told (`EDIT_TRACKS_INFO`).
    private var announcesSubtitles = false
    private var subtitlesTurnedOn = false
    private var notedNoSubtitleTrack = false
    /// The media receiver's address once it runs on the TV.
    private var transport: String?
    private var receiverSession: String?
    private var status: CastPayload.MediaStatus?
    private var statusAt = Date()
    /// Where to load the stream once both it and the receiver are ready.
    private var pendingLoad: Double?
    private var loadedAt: Date?
    /// The LOAD's request: an error answering it means the TV refuses the stream; one answering a PLAY or a PAUSE does not.
    private var loadRequestID = 0
    /// When the viewer last played or paused: a status the TV sent before it still says the old state.
    private var commandAt = Date.distantPast
    /// The TV played since this stream's LOAD. A film loaded paused reports 0 s until it plays: the phone showed 0:00.
    private var playedSinceLoad = false
    /// PLAY sent once after this stream's LOAD: an older Chromecast loads the film paused whatever `autoplay` says.
    private var nudgedSinceLoad = false
    private var heldPosition = 0.0
    private var wantsToPlay = true
    private var attempt = 0
    private var requestID = 0
    private var ticks = 0
    private var timer: Timer?
    private var lastNoted = ""

    /// How long the TV gets to start the film once asked: it downloads the playlist and the first segments.
    private static let loadDelay: TimeInterval = 30
    private static let connectDelay: TimeInterval = 10
    /// An error this soon after the film started playing is the stream's, not the TV leaving.
    private static let rightAfterStart: TimeInterval = 5
    /// How long after its LOAD the TV gets to list the stream's subtitle track.
    private static let subtitleTrackDelay: TimeInterval = 15
    /// How long after a tap the TV's statuses may still say the state before it.
    private static let commandSettling: TimeInterval = 2
    /// - Parameter endpoint: the TV's Cast service on the Wi-Fi.
    init(source: URL, endpoint: NWEndpoint, title: String?, artwork: URL?) {
        self.source = source
        self.endpoint = endpoint
        self.title = title
        self.artwork = artwork
    }

    var filmTime: Double {
        guard let status, pendingLoad == nil, playedSinceLoad else { return heldPosition }
        return status.currentTime + (status.playerState == "PLAYING" ? Date().timeIntervalSince(statusAt) : 0)
    }

    var summary: String {
        guard let status else { return "no media status yet" }
        return "\(status.playerState) \(status.idleReason ?? "") streamType \(status.streamType ?? "?") duration "
            + "\(status.duration.map { String(Int($0)) } ?? "?") seek \(status.canSeek) commands \(status.supportedMediaCommands)"
    }

    /// Converts around `seconds` with that sound track and loads the stream on the TV; replaces a stream under way.
    func start(at seconds: Double, audioTrack: Int32?) {
        attempt += 1
        let mine = attempt
        heldPosition = seconds
        pendingLoad = nil
        session?.stop()
        session = nil
        set(.starting)
        // While the film is prepared: the TV takes 7 to 13 s to open its media receiver (0.1 s when already open).
        if connection == nil { connect() }
        Task {
            do {
                if !hasLookedForPlan { (index, hasLookedForPlan) = (await MatroskaIndexLoader.index(for: source), true) }
                guard mine == attempt else { return }
                // Without the file's keyframe list the playlist grows as the film is converted: live again.
                guard let plan = index?.plan else { return fail(.conversion("no keyframe index, no whole-film playlist")) }
                let track = await subtitleTrack()
                guard mine == attempt else { return }
                let started = try await AirPlayVideoSession.start(source: source, at: seconds, audioTrack: audioTrack,
                                                                  audioChannels: Self.audioChannels, plan: plan,
                                                                  subtitles: track, servesFirstSegment: true) { [weak self] agent in
                    Task { @MainActor in
                        guard let self, self.receiverAgent == nil else { return }
                        self.receiverAgent = agent
                    }
                }
                guard mine == attempt else { return started.stop() }
                session = started
                (announcesSubtitles, subtitlesTurnedOn, notedNoSubtitleTrack) = (track != nil, false, false)
                pendingLoad = seconds
                loadIfReady()
            } catch {
                if mine == attempt { fail(.conversion(String(describing: error))) }
            }
        }
    }

    private func subtitleTrack() async -> AirPlaySubtitles? {
        guard let subtitle, let index else { return nil }
        if let subtitles, subtitles.choice == subtitle { return subtitles.track }
        let track = await AirPlaySubtitles.make(subtitle, source: source, index: index)
        subtitles = (subtitle, track)
        subtitleNotice = track == nil ? CastCompatibility.subtitlesUnreadableNotice : nil
        return track
    }

    /// Another subtitle choice. The stream goes again from here only when it changes what the TV shows: subtitles it
    /// cannot read leave the film as it is, and the panel says so (each choice used to reload the film on the TV).
    func change(subtitle choice: AirPlaySubtitleChoice?, at seconds: Double, audioTrack: Int32?) {
        subtitle = choice
        subtitleNotice = nil
        guard choice != nil, hasLookedForPlan else { return start(at: seconds, audioTrack: audioTrack) }
        Task {
            let track = await subtitleTrack()
            guard subtitle == choice else { return }
            guard track == nil else { return start(at: seconds, audioTrack: audioTrack) }
            CastDiagnostics.shared.note("Cast HLS: subtitles chosen that cannot go to the TV: the stream is not reloaded")
            onChange?()
        }
    }

    /// The state follows the tap at once: the TV says BUFFERING first, and the phone's button went back to « play »
    /// for an instant.
    func play() {
        wantsToPlay = true
        commandAt = Date()
        sendMedia(["type": "PLAY"])
        if state == .paused { set(.playing) }
    }

    func pause() {
        wantsToPlay = false
        commandAt = Date()
        sendMedia(["type": "PAUSE"])
        if state == .playing { set(.paused) }
    }

    func seek(to seconds: Double, audioTrack: Int32?) {
        // The playlist holds the whole film: the TV asks the phone for the part it jumps to.
        status?.currentTime = seconds
        heldPosition = seconds
        statusAt = Date()
        sendMedia(["type": "SEEK", "currentTime": seconds])
    }

    func stop() {
        stop(closingReceiver: true)
    }

    /// - Parameter closingReceiver: false when another film, or libVLC, takes the TV over next: the receiver app
    ///   stays open, so the next film starts at once.
    func stop(closingReceiver: Bool) {
        attempt += 1
        timer?.invalidate()
        timer = nil
        if closingReceiver, transport != nil {
            var stop: [String: Any] = ["type": "STOP"]
            if let receiverSession { stop["sessionId"] = receiverSession }
            send(stop, to: CastMessage.platform, namespace: CastMessage.receiver)
        } else {
            sendMedia(["type": "STOP"])
        }
        // Lets the last message leave before the socket closes.
        let closing = connection
        connection = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { closing?.cancel() }
        session?.stop()
        session = nil
    }

    // MARK: - Connection

    private func connect() {
        let tls = NWProtocolTLS.Options()
        // A Chromecast presents a certificate signed by Google's device authority, not by a public one, for a bare
        // IP address: there is no name to check. Only this session's playlist address travels on this link.
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, complete in complete(true) }, .main)
        let parameters = NWParameters(tls: tls)
        // The TV is on the Wi-Fi: a proxy set on the phone must not be asked the way to it (the link then never opens).
        parameters.preferNoProxies = true
        let connection = NWConnection(to: endpoint, using: parameters)
        self.connection = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            Task { @MainActor in
                guard let self, let connection, self.connection === connection else { return }
                switch state {
                case .ready: self.opened()
                case .failed(let error): self.fail(.receiver("connection: \(error)"))
                // Often a Wi-Fi blip the link recovers from: the connect deadline below still ends it.
                case .waiting(let error): self.note("connection waiting: \(error)")
                case .preparing: self.note("connecting to \(self.endpoint)")
                default: break
                }
            }
        }
        connection.start(queue: .main)
        receive(on: connection)
        // A link that neither opens nor fails would leave the film on « opening » for ever.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.connectDelay) { [weak self, weak connection] in
            guard let self, let connection, self.connection === connection, self.timer == nil else { return }
            self.fail(.receiver("connection: not open after \(Int(Self.connectDelay)) s"))
        }
    }

    private func opened() {
        note("connected to \(endpoint)")
        send(["type": "CONNECT"], to: CastMessage.platform, namespace: CastMessage.connection)
        send(["type": "LAUNCH", "appId": CastPayload.mediaReceiverApp], to: CastMessage.platform, namespace: CastMessage.receiver)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func receive(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self, weak connection] data, _, isComplete, error in
            Task { @MainActor in
                guard let self, let connection, self.connection === connection else { return }
                if let data { self.received.append(data) }
                while let message = CastMessage.next(in: &self.received) { self.handle(message) }
                if isComplete || error != nil { return self.fail(.receiver("connection closed")) }
                self.receive(on: connection)
            }
        }
    }

    /// Every second: the clock for the phone's player, the heartbeat a Chromecast drops a silent sender without,
    /// and the TV's position, which it only sends by itself when its state changes.
    private func tick() {
        ticks += 1
        if ticks % 5 == 0 { send(["type": "PING"], to: CastMessage.platform, namespace: CastMessage.heartbeat) }
        if ticks % 2 == 0, status != nil { sendMedia(["type": "GET_STATUS"], withSession: false) }
        if let loadedAt, !hasPlayed, Date().timeIntervalSince(loadedAt) > Self.loadDelay {
            return fail(.pictureNotTaken(afterSeconds: Int(Self.loadDelay)))
        }
        // From this stream's LOAD: a sound change loads the film again, after it had played.
        if announcesSubtitles, !subtitlesTurnedOn, !notedNoSubtitleTrack, hasPlayed, let loadedAt,
           Date().timeIntervalSince(loadedAt) > Self.subtitleTrackDelay {
            notedNoSubtitleTrack = true
            note("the TV listed no subtitle track: none shown")
        }
        onChange?()
    }

    // MARK: - Messages

    private func handle(_ message: CastMessage) {
        guard let payload = (try? JSONSerialization.jsonObject(with: Data(message.payload.utf8))) as? [String: Any],
              let type = payload["type"] as? String else { return }
        switch (message.namespace, type) {
        case (CastMessage.heartbeat, "PING"):
            send(["type": "PONG"], to: message.source, namespace: CastMessage.heartbeat)
        case (CastMessage.receiver, "RECEIVER_STATUS"):
            receiverChanged(to: CastPayload.mediaReceiver(payload))
        case (CastMessage.receiver, "LAUNCH_ERROR"):
            fail(.receiver("LAUNCH_ERROR \(payload["reason"] as? String ?? "")"))
        case (CastMessage.connection, "CLOSE"):
            // The platform closes the link when the TV is taken by something else.
            if message.source == transport || message.source == CastMessage.platform { fail(.receiver("closed by the TV")) }
        case (CastMessage.media, "MEDIA_STATUS"):
            guard let status = CastPayload.mediaStatus(payload) else { break }
            // The receiver's own words on an error (detailed error code, extended status): the report needs them.
            if status.idleReason == "ERROR" { note("error status: \(message.payload.prefix(400))") }
            mediaChanged(to: status)
        case (CastMessage.media, "LOAD_FAILED"), (CastMessage.media, "INVALID_REQUEST"), (CastMessage.media, "ERROR"):
            // Real receivers also answer these to a LOAD they cannot take: waiting for the 30 s deadline hid why. An
            // answer to a PAUSE or a PLAY is not the stream failing: an APP_ERROR to a pause ended a working cast
            // (2026-12-17). Request 0 is the TV's own player.
            let request = payload["requestId"] as? Int ?? 0
            guard type == "LOAD_FAILED" || !hasPlayed || request == 0 || request == loadRequestID else {
                return note("ignored: \(message.payload.prefix(160))")
            }
            fail(.refusedByTV(String(message.payload.prefix(160))))
        case (CastMessage.media, "LOAD_CANCELLED"):
            fail(.receiver("\(type) \(String(message.payload.prefix(160)))"))
        default:
            break
        }
    }

    private func receiverChanged(to receiver: (transport: String, session: String?)?) {
        guard let newTransport = receiver?.transport else {
            // The media receiver ran and no longer does: another app, or the TV's own remote, ended it.
            if transport != nil { fail(.receiver("media receiver closed on the TV")) }
            return
        }
        guard newTransport != transport else { return }
        transport = newTransport
        receiverSession = receiver?.session
        note("media receiver running at \(newTransport)")
        send(["type": "CONNECT"], to: newTransport, namespace: CastMessage.connection)
        loadIfReady()
    }

    private func loadIfReady() {
        guard let transport, let session, let seconds = pendingLoad else { return }
        pendingLoad = nil
        status = nil
        playedSinceLoad = false
        nudgedSinceLoad = false
        loadedAt = Date()
        requestID += 1
        loadRequestID = requestID
        note("LOAD \(session.playlist) at \(Int(seconds)) s")
        let payload = CastPayload.load(playlist: session.playlist, title: title, artwork: artwork, at: seconds,
                                       autoplay: wantsToPlay, requestID: requestID)
        write(CastMessage(destination: transport, namespace: CastMessage.media, payload: payload))
    }

    private func mediaChanged(to new: CastPayload.MediaStatus) {
        status = new
        statusAt = Date()
        if announcesSubtitles, !subtitlesTurnedOn, let track = new.subtitleTrackToTurnOn {
            subtitlesTurnedOn = true
            note("subtitles on: the TV's track \(track)")
            sendMedia(CastPayload.editTracks(active: [track]))
        }
        if summary != lastNoted {
            lastNoted = summary
            note("MEDIA_STATUS \(summary)")
        }
        switch new.playerState {
        case "PLAYING", "PAUSED":
            hasPlayed = true
            if new.playerState == "PLAYING" { playedSinceLoad = true }
            // A 2nd-generation Chromecast (CrKey 1.56, 2026-12-18) answered a LOAD with autoplay on by PAUSED: the
            // viewer had to press play. The statuses it sends meanwhile still say PAUSED: `commandAt` covers them.
            if new.playerState == "PAUSED", wantsToPlay, !playedSinceLoad, !nudgedSinceLoad {
                nudgedSinceLoad = true
                commandAt = Date()
                note("loaded paused despite autoplay: PLAY sent")
                sendMedia(["type": "PLAY"])
                onChange?()
                return
            }
            // Sent before the viewer's last tap: the button flipped back and forth, and the viewer tapped again.
            if Date().timeIntervalSince(commandAt) < Self.commandSettling, (new.playerState == "PLAYING") != wantsToPlay {
                onChange?()
                return
            }
            if new.playerState == "PLAYING", playingSince == nil { playingSince = Date() }
            set(new.playerState == "PLAYING" ? .playing : .paused)
        case "IDLE" where new.idleReason == "FINISHED":
            set(.ended)
        case "IDLE" where new.idleReason == "ERROR":
            // Before it ever played, the TV's player could not read the stream; right after it started, it could not
            // decode it; later, it lost it.
            if let playingSince, Date().timeIntervalSince(playingSince) < Self.rightAfterStart {
                stoppedRightAfterStart = true
                let after = String(format: "%.1f", Date().timeIntervalSince(playingSince))
                return fail(.receiver("the TV's player stopped on an error \(after) s after it started"))
            }
            fail(hasPlayed ? .receiver("the TV's player stopped on an error") : .refusedByTV("the TV's player stopped on an error"))
        default:
            // Buffering, or idle between two loads: the last state stands.
            onChange?()
        }
    }

    private func sendMedia(_ payload: [String: Any], withSession: Bool = true) {
        guard let transport, let status else { return }
        var payload = payload
        if withSession { payload["mediaSessionId"] = status.mediaSessionID }
        send(payload, to: transport, namespace: CastMessage.media)
    }

    private func send(_ payload: [String: Any], to destination: String, namespace: String) {
        requestID += 1
        var payload = payload
        if namespace == CastMessage.receiver || namespace == CastMessage.media { payload["requestId"] = requestID }
        write(CastMessage(destination: destination, namespace: namespace, payload: CastPayload.json(payload)))
    }

    private func write(_ message: CastMessage) {
        connection?.send(content: message.framed, completion: .contentProcessed { _ in })
    }

    private func fail(_ failure: AirPlayVideoFailure) {
        guard state != .failed else { return }
        self.failure = failure
        set(.failed)
    }

    private func set(_ newState: AirPlayVideoPlayback.State) {
        state = newState
        onChange?()
    }

    private func note(_ text: String) {
        CastDiagnostics.shared.note("Cast HLS: \(text)")
    }
}
