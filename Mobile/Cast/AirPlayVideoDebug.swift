#if DEBUG
import AVKit
import MobileVLCKit
import Network
import UIKit

/// `PLAID_DEBUG_AIRPLAY_VIDEO=documents:film.mkv` (or a link): converts that film at launch and plays the result in
/// the system player, whose AirPlay button sends it to a TV. Prints what the player does every 2 seconds.
@MainActor
enum AirPlayVideoDebug {
    private static var session: AirPlayVideoSession?
    private static var hasRun = false

    static func runIfAsked() {
        guard !hasRun, var link = ProcessInfo.processInfo.environment["PLAID_DEBUG_AIRPLAY_VIDEO"] else { return }
        hasRun = true // the root view appears more than once
        if link.hasPrefix("documents:"), let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            link = documents.appendingPathComponent(String(link.dropFirst("documents:".count))).absoluteString
        }
        guard let source = URL(string: link) else { return }
        Task {
            do {
                let started = Date()
                // `PLAID_DEBUG_AIRPLAY_VIDEO_AT=69`: converts from that second, as a jump or a hand-over mid-film does.
                let start = Double(ProcessInfo.processInfo.environment["PLAID_DEBUG_AIRPLAY_VIDEO_AT"] ?? "") ?? 0
                // `PLAID_DEBUG_AIRPLAY_VIDEO_WARMUP=4`: plays the film in a libVLC player first, as Plaid's player does
                // before AirPlay video takes over (its sound output may change libVLC's state).
                if let warmup = Double(ProcessInfo.processInfo.environment["PLAID_DEBUG_AIRPLAY_VIDEO_WARMUP"] ?? "") {
                    let route = AVAudioSession.sharedInstance().currentRoute.outputs.map { "\($0.portType.rawValue)" }.joined()
                    log("warm-up \(warmup) s, route \(route), latency \(AVAudioSession.sharedInstance().outputLatency)")
                    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
                    try? AVAudioSession.sharedInstance().setActive(true)
                    // `PLAID_DEBUG_AIRPLAY_VIDEO_WARMUP_VLC=0`: only the audio session, no libVLC playback.
                    let warm = VLCMediaPlayer()
                    let playsVLC = ProcessInfo.processInfo.environment["PLAID_DEBUG_AIRPLAY_VIDEO_WARMUP_VLC"] != "0"
                    if playsVLC { warm.media = VLCMedia(url: source); warm.play() }
                    try? await Task.sleep(for: .seconds(warmup))
                    if playsVLC { warm.stop() }
                    log("warm-up done, route \(AVAudioSession.sharedInstance().currentRoute.outputs.map { "\($0.portType.rawValue)" }.joined())")
                }
                // `PLAID_DEBUG_PLAYER_CAST=Salon`: the whole player path (scripts/cast-sim/check.sh).
                if let name = ProcessInfo.processInfo.environment["PLAID_DEBUG_PLAYER_CAST"] {
                    return await runPlayerCast(of: source, to: name, at: start)
                }
                // `PLAID_DEBUG_CAST_HOST=192.168.1.20`: sends the film to that Chromecast as a whole-film stream
                // (`ChromecastPlayback`), jumps to 120 s, pauses, resumes and stops, printing what the TV answers.
                if let host = ProcessInfo.processInfo.environment["PLAID_DEBUG_CAST_HOST"] {
                    return await runCast(of: source, to: .hostPort(host: NWEndpoint.Host(host), port: 8009), at: start)
                }
                // `PLAID_DEBUG_CAST_NAME=Salon`: the same, to the Chromecast libVLC lists under that name, reached
                // the way the player reaches it (`ChromecastFinder.service(for:)`).
                if let name = ProcessInfo.processInfo.environment["PLAID_DEBUG_CAST_NAME"] {
                    let finder = ChromecastFinder.shared
                    finder.start()
                    try? await Task.sleep(for: .seconds(6))
                    for device in finder.devices {
                        log("libVLC device « \(device.name) » icon « \(device.iconURI) » → \(finder.service(for: device).map { "\($0.model ?? "?") at \($0.endpoint)" } ?? "not announced")")
                    }
                    guard let service = finder.devices.first(where: { $0.name.hasPrefix(name) }).flatMap(finder.service(for:)) else {
                        return log("no Cast service for « \(name) » among \(finder.services.map(\.name))")
                    }
                    return await runCast(of: source, to: service.endpoint, at: start)
                }
                let index = await MatroskaIndexLoader.index(for: source)
                let plan = index?.plan
                log("plan: \(plan.map { "\($0.segments.count) segments" } ?? "none")")
                // `PLAID_DEBUG_AIRPLAY_VIDEO_SUBTITLE=2`: that libVLC subtitle track id goes with the film.
                var subtitles: AirPlaySubtitles?
                if let index, let track = ProcessInfo.processInfo.environment["PLAID_DEBUG_AIRPLAY_VIDEO_SUBTITLE"].flatMap({ Int32($0) }) {
                    subtitles = await AirPlaySubtitles.make(AirPlaySubtitleChoice(track: track, file: nil), source: source, index: index)
                    log("subtitles: \(subtitles.map { "« \($0.name) »" } ?? "none")")
                }
                let session = try await AirPlayVideoSession.start(source: source, at: start,
                    // `PLAID_DEBUG_AIRPLAY_VIDEO_AUDIO=1`: that libVLC sound track id, as the player passes it.
                    audioTrack: ProcessInfo.processInfo.environment["PLAID_DEBUG_AIRPLAY_VIDEO_AUDIO"].flatMap { Int32($0) }, plan: plan,
                    subtitles: subtitles)
                self.session = session
                log("ready in \(String(format: "%.1f", Date().timeIntervalSince(started))) s: \(session.playlist)")
                // `PLAID_DEBUG_AIRPLAY_VIDEO_SERVE_ONLY=1`: no player here, the Mac alone asks for segments to measure them.
                guard ProcessInfo.processInfo.environment["PLAID_DEBUG_AIRPLAY_VIDEO_SERVE_ONLY"] == nil else {
                    // The notes the cast report would carry (subtitles read, relay), as they come.
                    var printed = 0
                    Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                        let notes = CastDiagnostics.shared.text.split(separator: "\n").filter { $0.contains("###") }
                        for note in notes.dropFirst(printed) { log("NOTE \(note)") }
                        printed = notes.count
                    }
                    return
                }
                let player = AVPlayer(url: session.playlist)
                // As `AirPlayVideoPlayback` does: the stream's subtitle track is turned on, not left to caption settings.
                if subtitles != nil, let item = player.currentItem,
                   let group = try? await item.asset.loadMediaSelectionGroup(for: .legible), let option = group.options.first {
                    item.select(option, in: group)
                    log("subtitles turned on: « \(option.displayName) »")
                }
                // A whole-film playlist starts at the film's start: go where the conversion was asked to start.
                if session.isWholeFilm { await player.seek(to: CMTime(seconds: start, preferredTimescale: 600)) }
                present(player)
                // `PLAID_DEBUG_AIRPLAY_VIDEO_STOP=40`: ends the session after that many seconds, to check it lets go.
                if let delay = Double(ProcessInfo.processInfo.environment["PLAID_DEBUG_AIRPLAY_VIDEO_STOP"] ?? "") {
                    try? await Task.sleep(for: .seconds(delay))
                    player.replaceCurrentItem(with: nil)
                    session.stop()
                    self.session = nil
                    log("stopped")
                }
            } catch {
                log("failed: \(error)")
            }
        }
    }

    private static var cast: ChromecastPlayback?
    private static var engine: VLCPlayerEngine?

    /// Plays the film in the player's own engine, sends it to the Chromecast of that name as « Lire sur » does, then
    /// pauses, resumes, jumps and brings it back to the phone, printing what the engine shows and the cast report.
    private static func runPlayerCast(of source: URL, to name: String, at start: Double) async {
        let engine = VLCPlayerEngine()
        self.engine = engine
        engine.mediaTitle = "Plaid cast check"
        engine.open(source, startAt: start)
        let finder = ChromecastFinder.shared
        finder.start()
        let clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                log("player \(engine.phase) time \(Int(engine.currentTime))/\(Int(engine.duration)) cast \(engine.castName ?? "-") remote \(engine.isOnRemoteVideo) audio \(engine.selectedAudioID) subtitle \(engine.selectedSubtitleID)")
            }
        }
        defer { clock.invalidate() }
        var device: VLCRendererItem?
        for _ in 0..<20 where device == nil || finder.service(for: device!) == nil {
            try? await Task.sleep(for: .seconds(1))
            device = finder.devices.first { $0.name.hasPrefix(name) }
        }
        guard let device else { return log("player no device named \(name) among \(finder.devices.map(\.name))") }
        // `PLAID_DEBUG_PLAYER_CAST_TRACKS=1`: during the cast, the other sound track, then the first subtitle track;
        // `=audio`: the sound track only.
        let tracksAsked = ProcessInfo.processInfo.environment["PLAID_DEBUG_PLAYER_CAST_TRACKS"]
        let allTrackSteps: [(String, Double, () -> Void)] = tracksAsked == nil ? [] : [
            ("AUDIO other", 14, {
                log("player sound tracks \(engine.audioTracks.map { "\($0.id) « \($0.name) »" })")
                if let other = engine.audioTracks.first(where: { $0.id >= 0 && $0.id != engine.selectedAudioID }) { engine.selectAudio(other.id) }
            }),
            ("SUBTITLE first", 14, {
                log("player subtitle tracks \(engine.subtitleTracks.map { "\($0.id) « \($0.name) »" })")
                if let first = engine.subtitleTracks.first(where: { $0.id >= 0 }) { engine.selectSubtitle(first.id) }
            }),
        ]
        let trackSteps = tracksAsked == "audio" ? Array(allTrackSteps.prefix(1)) : allTrackSteps
        // `PLAID_DEBUG_PLAYER_CAST_PAUSE=90`: how long the pause lasts. `PLAID_DEBUG_PLAYER_CAST_NEXT=other.mkv`: a film in
        // Documents opened on the TV after the jump, as the next episode is.
        let pause = Double(ProcessInfo.processInfo.environment["PLAID_DEBUG_PLAYER_CAST_PAUSE"] ?? "") ?? 6
        let nextSteps: [(String, Double, () -> Void)] = ProcessInfo.processInfo.environment["PLAID_DEBUG_PLAYER_CAST_NEXT"].map { next in
            [("NEXT film", 14, {
                engine.stop(keepsTV: true)
                engine.open(source.deletingLastPathComponent().appendingPathComponent(next), startAt: 0)
            })]
        } ?? []
        // `PLAID_DEBUG_PLAYER_CAST_PAUSED=1`: the film is paused on the phone when it goes to the TV.
        let pausedFirst: [(String, Double, () -> Void)] = ProcessInfo.processInfo.environment["PLAID_DEBUG_PLAYER_CAST_PAUSED"] == nil ? [] : [
            ("PAUSE before casting", 4, { engine.pause() }),
        ]
        let steps: [(String, Double, () -> Void)] = pausedFirst + [
            ("CAST to \(device.name)", 4, { engine.cast(to: device) }),
        ] + trackSteps + [
            ("PAUSE", 25, { engine.pause() }),
            ("PLAY", pause, { engine.play() }),
            ("SEEK 40", 8, { engine.seek(to: 40) }),
        ] + nextSteps + [
            ("BACK to the phone", 14, { engine.cast(to: nil) }),
            ("STOP", 5, { engine.stop() }),
        ]
        for (label, delay, action) in steps {
            try? await Task.sleep(for: .seconds(delay))
            log("player \(label)")
            action()
        }
        for line in CastDiagnostics.shared.text.split(separator: "\n").suffix(60) { log("REPORT \(line)") }
        self.engine = nil
        log("player DONE")
    }

    private static func runCast(of source: URL, to endpoint: NWEndpoint, at start: Double) async {
        let cast = ChromecastPlayback(source: source, endpoint: endpoint, title: "Plaid debug cast", artwork: nil)
        self.cast = cast
        cast.onChange = { [weak cast] in
            guard let cast else { return }
            log("cast \(cast.state) time \(String(format: "%.1f", cast.filmTime)) | \(cast.summary) | \(cast.failure?.summary ?? "-")")
        }
        // The report this cast would send, printed at the end.
        CastDiagnostics.shared.beginSession()
        cast.start(at: start, audioTrack: nil)
        try? await Task.sleep(for: .seconds(8))
        log("cast SEEK 120"); cast.seek(to: 120, audioTrack: nil)
        try? await Task.sleep(for: .seconds(4))
        log("cast PAUSE"); cast.pause()
        try? await Task.sleep(for: .seconds(3))
        log("cast PLAY"); cast.play()
        try? await Task.sleep(for: .seconds(3))
        log("cast STOP"); cast.stop()
        for line in CastDiagnostics.shared.endSession() { log("REPORT \(line)") }
        self.cast = nil
    }

    private static func present(_ player: AVPlayer) {
        let controller = AVPlayerViewController()
        controller.player = player
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        scene?.keyWindow?.rootViewController?.present(controller, animated: false) { player.play() }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                let item = player.currentItem
                let disk = (try? FileManager.default.subpathsOfDirectory(atPath: FileManager.default.temporaryDirectory.path))?.filter { $0.hasSuffix(".m4s") }.count ?? -1
                log("status \(item?.status.rawValue ?? -1) time \(String(format: "%.1f", player.currentTime().seconds)) external \(player.isExternalPlaybackActive) segments on disk \(disk) error \(item?.error?.localizedDescription ?? "-")")
            }
        }
    }

    private static func log(_ line: String) {
        FileHandle.standardError.write(Data("AIRPLAYVIDEO \(line)\n".utf8))
    }
}
#endif
