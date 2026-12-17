import Foundation
import Observation
// Same libVLC build on both platforms (scripts/fetch-vlckit.sh); only the framework name differs.
#if os(tvOS)
import TVVLCKit
#else
import MobileVLCKit
#endif
import UIKit
import AVFoundation

/// libVLC-backed engine: plays Matroska, DTS/TrueHD and embedded SRT/PGS subtitles that AVPlayer cannot (see ADR 0007).
@MainActor
@Observable
final class VLCPlayerEngine: NSObject {
    enum Phase: Equatable { case idle, opening, playing, paused, ended, failed }

    private(set) var phase: Phase = .idle {
        didSet {
            #if os(iOS)
            if let diagnosedDevice, phase != oldValue { CastDiagnostics.shared.note("phase \(phase) on \(diagnosedDevice)") }
            castKeepAlive.set(active: isCasting && phase != .idle)
            #endif
        }
    }
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var audioTracks: [MediaTrack] = []
    private(set) var subtitleTracks: [MediaTrack] = []
    /// The extension's subtitle file added to this film, if any: a TV gets it when its track is the one shown.
    @ObservationIgnored private var addedSubtitle: URL?
    private(set) var selectedAudioID: Int32 = -1
    private(set) var selectedSubtitleID: Int32 = -1
    /// Frames per second of the video track, once libVLC knows it.
    private(set) var videoFrameRate: Double?
    /// Seconds the subtitles are shifted by, for this film only; positive shows them later.
    private(set) var subtitleDelay: Double = 0
    /// Seconds of actual playback since the media opened; used to detect "sound but no picture".
    private(set) var playedSeconds: Double = 0
    /// The file's chapters, when it has any: an « Ending » one tells where the credits start (ADR 0054).
    private(set) var chapters: [UpNext.Chapter] = []

    /// Called once the engine reports it is playing and the track lists are known.
    @ObservationIgnored var onPlaying: (() -> Void)?
    #if os(iOS)
    /// libVLC's pictures go to an Apple display layer, the kind Picture in Picture takes (ADR 0094).
    @ObservationIgnored let frameSink = VLCFrameSink()
    @ObservationIgnored var videoView: UIView { frameSink.view }
    /// False when this libVLC lacks the callbacks: it draws into the view itself, and there is no Picture in Picture.
    @ObservationIgnored private var drawsThroughFrameSink = false
    #else
    @ObservationIgnored let videoView = UIView()
    #endif
    @ObservationIgnored private(set) var currentURL: URL?
    /// The per-media options the current source was opened with (its headers): previews open it the same way.
    @ObservationIgnored private(set) var currentOptions: [String] = []
    @ObservationIgnored private let player: VLCMediaPlayer
    @ObservationIgnored private var lastTimeSample: Double?
    @ObservationIgnored private var didNotifyPlaying = false
    /// Every track was announced and the default ones chosen (`onTracksKnown`).
    @ObservationIgnored private var tracksAreKnown = false
    @ObservationIgnored private var resumeRequested = true
    /// The tracks the viewer had before libVLC opened this film again, chosen back once it plays.
    @ObservationIgnored private var keptTracks: KeptTracks?
    private struct KeptTracks { var audio: Int32; var subtitle: Int32; var added: URL? }
    @ObservationIgnored var onTracksKnown: (() -> Void)?
    @ObservationIgnored private var tracksKnownTask: Task<Void, Never>?
    @ObservationIgnored private var probe = PlaybackProbe()

    /// libVLC network buffer in milliseconds: the wait before playback starts, traded against stalls.
    static let networkCaching = 4000
    /// Debug builds can override it at launch (`PLAID_NETWORK_CACHING`) to compare values on the
    /// same stream without rebuilding.
    private static var effectiveNetworkCaching: Int {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["PLAID_NETWORK_CACHING"].flatMap(Int.init) { return override }
        #endif
        return networkCaching
    }

    /// What VLCKit starts its shared library with; a player created with options gets none of them unless repeated.
    private static let libraryDefaults = [
        "--no-color", "--no-osd", "--no-video-title-show", "--no-snapshot-preview",
        "--http-reconnect", "--text-renderer=freetype", "--avi-index=3", "--audio-resampler=soxr",
    ]

    private static var cachedLibrary: (options: [String], library: VLCLibrary)?
    #if DEBUG
    /// The handle libVLC's log is written through: markers share it, so they land in order among its lines.
    private static var debugLogHandle: FileHandle?

    private static func debugMark(_ text: String) {
        let stamp = Date().formatted(.iso8601.time(includingFractionalSeconds: true))
        let line = "### \(stamp) \(text) | \(audioSessionSummary())"
        debugLogHandle?.write(Data((line + "\n").utf8))
        print(line)
        fflush(stdout) // a console capture reads a pipe: without this, a few lines wait in the buffer forever
    }

    private static func audioSessionSummary() -> String {
        let session = AVAudioSession.sharedInstance()
        let outputs = session.currentRoute.outputs.map { "\($0.portType.rawValue):\($0.portName)" }.joined(separator: ",")
        return "route=\(outputs) outputLatency=\(String(format: "%.3f", session.outputLatency))s ioBuffer=\(String(format: "%.3f", session.ioBufferDuration))s category=\(session.category.rawValue)/\(session.mode.rawValue)"
    }

    private var audioStats: String {
        guard let stats = player.media?.statistics else { return "no stats" }
        return "decoded \(stats.decodedAudio) played \(stats.playedAudioBuffers) lost \(stats.lostAudioBuffers)"
    }

    /// `PLAID_DEBUG_PAUSE_TEST=1`: once playing, pause for 4 s then resume. `=2`: seek, then tap pause at once, while
    /// libVLC is still buffering. Each step is marked in the libVLC log.
    private func runDebugPauseScript() {
        let mode = ProcessInfo.processInfo.environment["PLAID_DEBUG_PAUSE_TEST"]
        guard mode == "1" || mode == "2" || mode == "3" || mode == "4" else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(8))
            if mode == "4" {
                // `=4`: three +10 s skips, each timed until the clock runs again past its target.
                for round in 1...3 {
                    let target = currentTime + 10
                    let start = Date()
                    seek(to: target)
                    var resumed: Double?
                    for _ in 0..<120 {
                        try? await Task.sleep(for: .milliseconds(50))
                        if currentTime > target + 0.2 { resumed = Date().timeIntervalSince(start); break }
                    }
                    Self.debugMark("SKIP \(round): playing again after \(resumed.map { String(format: "%.2f", $0) } ?? ">6") s")
                    try? await Task.sleep(for: .seconds(3))
                }
                return
            }
            if mode == "3" {
                // `=3`: switch to the other audio track and mark the clock every 500 ms for 8 s.
                let other = audioTracks.first { $0.id >= 0 && $0.id != selectedAudioID }
                Self.debugMark("SWITCH audio from \(selectedAudioID) to \(other?.id ?? -9), clock \(currentTime)")
                if let other { selectAudio(other.id) }
                for _ in 0..<16 {
                    try? await Task.sleep(for: .milliseconds(500))
                    Self.debugMark("tick clock \(currentTime) state \(player.state.rawValue)")
                }
                return
            }
            if mode == "2" {
                seek(to: 40)
                try? await Task.sleep(for: .milliseconds(100))
                Self.debugMark("TAP PAUSE during buffering: state \(player.state.rawValue) isPlaying \(player.isPlaying)")
                togglePlayPause()
                try? await Task.sleep(for: .seconds(3))
                Self.debugMark("RESULT: state \(player.state.rawValue) (6 = paused) phase \(phase) clock \(currentTime)")
                return
            }
            // `PLAID_DEBUG_PAUSE_SECONDS`: how long the pause lasts (4 by default).
            let pause = ProcessInfo.processInfo.environment["PLAID_DEBUG_PAUSE_SECONDS"].flatMap(Double.init) ?? 4
            Self.debugMark("PAUSE requested, clock \(currentTime) \(audioStats)")
            togglePlayPause()
            try? await Task.sleep(for: .seconds(pause))
            Self.debugMark("PLAY requested, clock \(currentTime) phase before \(phase)")
            togglePlayPause()
            for _ in 0..<24 {
                try? await Task.sleep(for: .milliseconds(250))
                Self.debugMark("tick clock \(currentTime) phase \(phase) \(audioStats)")
            }
            Self.debugMark("END, clock \(currentTime)")
        }
    }
    #endif

    /// One libVLC instance per style, not per player: SwiftUI builds a player each time the cover is re-evaluated,
    /// and an instance is expensive.
    private static func library(options: [String]) -> VLCLibrary {
        if let cachedLibrary, cachedLibrary.options == options { return cachedLibrary.library }
        let library: VLCLibrary = VLCLibrary(options: options)
        #if DEBUG
        // `PLAID_VLC_LOG=console` or `=/path`: libVLC's own log, to read what audio and video do around a pause.
        // `documents:name.log`: a file in the app's Documents folder, which `devicectl device copy from` reads back
        // when the console cannot be attached.
        let logTarget = ProcessInfo.processInfo.environment["PLAID_VLC_LOG"].map { target in
            guard target.hasPrefix("documents:"), let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return target }
            return documents.appendingPathComponent(String(target.dropFirst("documents:".count))).path
        }
        if logTarget == "console" {
            let logger = VLCConsoleLogger()
            logger.level = .debug
            library.loggers = [logger]
        } else if let path = logTarget,
           FileManager.default.createFile(atPath: path, contents: nil), let handle = FileHandle(forWritingAtPath: path) {
            let logger = VLCFileLogger(fileHandle: handle)
            logger.level = .debug
            library.loggers = [logger]
            debugLogHandle = handle
        }
        #endif
        cachedLibrary = (options, library)
        return library
    }

    private static var screen: SubtitleStyle.Screen {
        #if os(tvOS)
        .television
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? .tablet : .phone
        #endif
    }

    /// The subtitle style is read once, when playback starts: libVLC only takes it when the player is created.
    init(subtitles: SubtitleStyle? = nil) {
        let style = subtitles ?? SystemCaptionStyle.resolved()
        player = VLCMediaPlayer(library: Self.library(options: Self.libraryDefaults + style.rendererOptions(on: Self.screen)))
        super.init()
        videoView.backgroundColor = .black
        #if os(iOS)
        drawsThroughFrameSink = Self.usesFrameSink && frameSink.install(on: player)
        if !drawsThroughFrameSink { player.drawable = videoView }
        #if DEBUG
        probeFrameSink()
        #endif
        #else
        player.drawable = videoView
        #endif
        player.delegate = self
    }

    var hasVideoOutput: Bool { player.hasVideoOut }

    /// The Chromecast the picture goes to; nil while it plays on this screen.
    private(set) var castName: String?
    /// Why the film came back from a TV, for the viewer; nil when nothing needs saying.
    private(set) var castNotice: String?
    /// What the track panel says of the subtitles during a cast, when they do not reach the TV.
    private(set) var castSubtitlesNotice: String?
    #if os(iOS)
    /// The device itself: two TVs of the same model share a name.
    @ObservationIgnored private(set) var castRenderer: VLCRendererItem?
    /// libVLC itself casts: not the whole-film stream, nor the film still opening here before it goes to the TV.
    private var castsWithLibVLC = false
    /// On from a cast's first phase to the player's stop, so that a locked phone keeps serving the film.
    @ObservationIgnored private let castKeepAlive = CastKeepAlive()
    #endif
    var isCasting: Bool { castName != nil }
    /// A cast that cannot show subtitles: libVLC's own (the whole-film stream carries them).
    var castLacksSubtitles: Bool {
        #if os(iOS)
        castsWithLibVLC
        #else
        false
        #endif
    }
    /// The film plays on an AirPlay screen as video, converted on the phone (`AirPlayVideoPlayback`, iPhone only).
    private(set) var isOnAirPlayVideo = false
    /// libVLC was stopped and a TV plays the phone's HLS stream (AirPlay video or a Chromecast): the TV has the clock
    /// and its own deadline for a stream that never comes.
    var isOnRemoteVideo: Bool {
        #if os(iOS)
        remote != nil
        #else
        false
        #endif
    }
    /// The picture is elsewhere, with its own clock: no picture or no local clock is not a broken source.
    var playsElsewhere: Bool { isCasting || isOnAirPlayVideo }
    /// The picture is in the system Picture in Picture window (ADR 0094, iPhone only), set by `PictureInPicture`.
    var isInPictureInPicture = false
    /// The picture is off on purpose (another screen, or the app in the background): no picture is not a broken source.
    var expectsPicture: Bool {
        !playsElsewhere && hiddenVideoTrack == nil && Date().timeIntervalSince(pictureBackAt) > 6
    }
    @ObservationIgnored private var hiddenVideoTrack: Int32?
    /// The picture takes a moment to come back after the background.
    @ObservationIgnored private var pictureBackAt = Date.distantPast

    /// Turns the video track off for a long stay in the background (`NowPlaying`), and back on: the sound goes on.
    func setVideoHidden(_ hidden: Bool) {
        #if DEBUG
        Self.debugMark("VIDEO hidden \(hidden) clock \(currentTime) \(audioStats)")
        if !hidden { markPictureBack() }
        #endif
        if hidden {
            guard hiddenVideoTrack == nil, player.currentVideoTrackIndex >= 0 else { return }
            hiddenVideoTrack = player.currentVideoTrackIndex
            player.currentVideoTrackIndex = -1
        } else if let track = hiddenVideoTrack {
            player.currentVideoTrackIndex = track
            hiddenVideoTrack = nil
            pictureBackAt = Date()
            // A decoder restarted mid-stream draws nothing before the next key frame, and nothing at all while
            // paused: seeking to the current position restarts it on a key frame.
            // While playing this cuts the sound for an instant; waiting for the key frame took up to 10 s.
            if player.isSeekable { player.time = player.time }
        }
    }

    #if DEBUG
    /// Marks how long the next picture takes to reach the screen, and what the sound lost meanwhile.
    private func markPictureBack() {
        let shown = player.media?.statistics.displayedPictures ?? 0
        let start = Date()
        Task { @MainActor in
            for _ in 0..<300 {
                try? await Task.sleep(for: .milliseconds(50))
                guard (player.media?.statistics.displayedPictures ?? 0) > shown else { continue }
                let delay = String(format: "%.2f", Date().timeIntervalSince(start))
                return Self.debugMark("PICTURE back after \(delay) s, clock \(currentTime) \(audioStats)")
            }
            Self.debugMark("PICTURE not back after 15 s \(audioStats)")
        }
    }
    #endif

    #if os(iOS)
    /// Sends playback to a Chromecast, or back here with nil. A film whose length is known goes as a whole-film HLS
    /// stream the TV can seek in (`ChromecastPlayback`); when the TV refuses it, or for a speaker, libVLC casts
    /// instead: it remuxes the file and converts the sound as it streams, which a TV shows as a live programme.
    func cast(to renderer: VLCRendererItem?) {
        guard let url = currentURL else { return }
        castNotice = nil
        let resume = currentTime
        let reason = renderer == nil ? "back on this device (picked in « Lire sur »)" : "switched to another device"
        let wasOnStream = remote != nil
        endRemoteVideo(isCasting ? reason : "switched to a Chromecast")
        player.stop()
        if isCasting, !wasOnStream { endCastSession(reason) }
        castRenderer = renderer
        castName = renderer?.name
        guard let renderer else {
            player.setRendererItem(nil)
            return open(url, startAt: resume, options: currentOptions)
        }
        send(url, to: renderer, at: resume)
    }

    /// The film to that device: the whole-film stream for a TV, libVLC's own cast for a speaker or a film that cannot
    /// go that way.
    private func send(_ url: URL, to renderer: VLCRendererItem, at resume: Double) {
        let video = renderer.flags & Int32(VLCRendererPlay.playsVideo.rawValue) != 0
        if diagnosedDevice == nil { beginDiagnostic(device: "Cast « \(renderer.name) »") }
        CastDiagnostics.shared.note("cast to « \(renderer.name) » (\(renderer.type), video \(video)) at \(Int(resume)) s: \(url)")
        if video, duration > 0, beginCastStream(of: url, at: resume) { return }
        guard video, duration == 0 else { return castWithLibVLC(url, at: resume) }
        // Picked while the film still opens, or a next episode: its length comes from libVLC within a few seconds, and
        // without it the TV gets a live stream it cannot seek in (the simulator's 3rd generation, 2026-12-08).
        player.setRendererItem(nil)
        openInLibVLC(url, startAt: resume, options: currentOptions)
        Task { [weak self] in
            for _ in 0..<Self.lengthWaitSteps {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.castRenderer === renderer, self.remote == nil, self.currentURL == url else { return }
                // The viewer's usual tracks too: chosen after the stream left, they would make it start again.
                if self.duration > 0, self.tracksAreKnown || self.didNotifyPlaying { break }
            }
            guard let self, self.castRenderer === renderer, self.remote == nil, self.currentURL == url else { return }
            let at = self.currentTime > 0 ? self.currentTime : resume
            self.player.stop()
            if self.duration > 0, self.beginCastStream(of: url, at: at) { return }
            CastDiagnostics.shared.note("film length still unknown: libVLC casts, timeline shown as live")
            self.castWithLibVLC(url, at: at)
        }
    }

    /// 250 ms steps waited for the film's length before casting: 8 s.
    private static let lengthWaitSteps = 32

    /// False when the TV's address is unknown: the cast then goes through libVLC.
    private func beginCastStream(of url: URL, at seconds: Double) -> Bool {
        #if DEBUG
        // `PLAID_DEBUG_CAST_LIBVLC=1`: libVLC's own cast, as on a TV that refuses the whole-film stream.
        if ProcessInfo.processInfo.environment["PLAID_DEBUG_CAST_LIBVLC"] != nil { return false }
        #endif
        guard let service = castRenderer.flatMap(ChromecastFinder.shared.service(for:)) else {
            CastDiagnostics.shared.note("no single Cast announcement has this name: libVLC casts, timeline shown as live")
            return false
        }
        let wasPaused = phase == .paused
        player.setRendererItem(nil)
        let playback = ChromecastPlayback(source: url, endpoint: service.endpoint, title: mediaTitle, artwork: mediaArtworkURL)
        playback.subtitle = airPlaySubtitle
        playback.onChange = { [weak self] in self?.remoteChanged() }
        remote = playback
        phase = .opening
        if wasPaused { playback.pause() }
        playback.start(at: seconds, audioTrack: remoteAudioTrack)
        return true
    }

    private func castWithLibVLC(_ url: URL, at seconds: Double) {
        defer { castsWithLibVLC = true }
        player.setRendererItem(castRenderer)
        attachCastLogger()
        // Same headers as the phone: a source that needs them refuses the cast without.
        openInLibVLC(url, startAt: seconds, options: currentOptions)
    }

    /// A sound change during libVLC's cast. Switching the track under the running stream broke it: the TV failed on the
    /// next resume, and libVLC fell back to a conversion the phone cannot make (the simulator, and a tester's report).
    /// The cast starts again from here with that track chosen from the start, as a first cast does.
    private func castAgainWithLibVLC(_ url: URL, audioTrack id: Int32) {
        let resume = max(Double(player.time.intValue) / 1000, currentTime)
        CastDiagnostics.shared.note("sound track \(id): libVLC casts again from \(Int(resume)) s")
        player.stop()
        // Off the TV first, as before a first cast: a new stream on the same output made the TV fail to decode.
        player.setRendererItem(nil)
        currentOptions = CastCompatibility.libVLCOptions(currentOptions, audioTrack: id)
        castWithLibVLC(url, at: resume)
    }

    /// The whole-film stream failed. Before the TV ever played it, the film is one this TV cannot take that way:
    /// libVLC casts it. After, the TV left (switched off, another app): the film comes back to the phone.
    private func castStreamFailed(_ cast: ChromecastPlayback, reason: String) {
        guard let url = currentURL else { return }
        let resume = currentTime
        learnReceiver(of: cast)
        if case .refusedByTV = cast.failure { learnCastOutcome(played: false) }
        guard !cast.hasPlayed || cast.stoppedRightAfterStart else {
            // Paused on the TV, it comes back paused: a TV closes a film left paused for long, and the phone must not
            // start playing by itself then.
            let (staysPaused, length) = (phase == .paused, duration)
            endRemoteVideo(reason)
            castRenderer = nil
            castName = nil
            openInLibVLC(url, startAt: resume, options: currentOptions, paused: staysPaused)
            // libVLC only tells both once it plays.
            if staysPaused { (duration, phase) = (length, .paused) }
            return
        }
        // libVLC would convert any other picture with an encoder the phone lacks: the TV would play the sound alone.
        if let video = videoFormat, !CastCompatibility.libVLCCastKeepsPicture(videoCodec: video.codec) {
            CastDiagnostics.shared.note("whole-film stream refused (\(reason)): \(video.codec) cannot go through libVLC either, back on this device")
            castNotice = CastCompatibility.pictureRefusedNotice(device: castName ?? "La TV", format: castMedia?.label ?? video.codec)
            endRemoteVideo(reason)
            castRenderer = nil
            castName = nil
            return open(url, startAt: resume, options: currentOptions)
        }
        CastDiagnostics.shared.note("whole-film stream refused (\(reason)): libVLC casts instead")
        cast.stop(closingReceiver: false)
        remote = nil
        lastRemoteState = nil
        castWithLibVLC(url, at: resume)
    }

    /// The Chromecast or AirPlay screen the running diagnostic is about, as its report names it.
    @ObservationIgnored private var diagnosedDevice: String?

    private func beginDiagnostic(device: String) {
        diagnosedDevice = device
        _ = Self.appStateNotes
        let log = CastDiagnostics.shared
        log.beginSession()
        // What the film is: a TV that shows nothing, or plays without sound, usually cannot take one of these.
        log.note("film: \(filmFormat)")
        // Every device found, not only the one picked: a TV missing from « Lire sur » is missing here too.
        let finder = ChromecastFinder.shared
        let devices = finder.devices.map { "\(finder.label(for: $0)) [\($0.type), \(finder.service(for: $0).map { "\($0.model ?? "?") at \($0.endpoint)" } ?? "not announced")]" }
        log.note("devices found: \(devices.isEmpty ? "none" : devices.joined(separator: "; "))")
    }

    /// The tracks libVLC read in the film: codec and size of the picture, codec and channels of each sound track.
    private var filmFormat: String {
        let tracks = (player.media?.tracksInformation as? [[String: Any]] ?? []).compactMap { track -> String? in
            let codec = CastDiagnostics.fourCC((track[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value ?? 0)
            switch track[VLCMediaTracksInformationType] as? String {
            case VLCMediaTracksInformationTypeVideo:
                return "video \(codec) \(track[VLCMediaTracksInformationVideoWidth] ?? "?")x\(track[VLCMediaTracksInformationVideoHeight] ?? "?")"
            case VLCMediaTracksInformationTypeAudio:
                return "audio \(codec) \(track[VLCMediaTracksInformationAudioChannelsNumber] ?? "?") ch \(track[VLCMediaTracksInformationLanguage] ?? "")"
            default:
                return nil
            }
        }
        return "\(Int(duration)) s, \(tracks.isEmpty ? "tracks unknown" : tracks.joined(separator: ", "))"
    }

    /// Notes when the app leaves the screen or the phone locks, once for every player: a cast that dies half a minute
    /// after one of these was not ended by the TV. Outside a cast the lines only reach the export file.
    private static let appStateNotes: Void = {
        for (name, text) in [(UIApplication.didEnterBackgroundNotification, "app in the background"),
                             (UIApplication.willEnterForegroundNotification, "app back in the foreground"),
                             (UIApplication.protectedDataWillBecomeUnavailableNotification, "phone locked"),
                             (UIApplication.didReceiveMemoryWarningNotification, "memory warning")] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                CastDiagnostics.shared.note(text)
            }
        }
    }()

    /// A tap in the phone's player during a cast: what follows without one came from the TV or from Plaid itself.
    private func noteFromPhone(_ action: String) {
        if diagnosedDevice != nil { CastDiagnostics.shared.note("phone: \(action) at \(Int(currentTime)) s") }
    }

    /// Ends the running cast's diagnostic (Chromecast or AirPlay video): noted and sent to the server (ADR 0060).
    private func endCastSession(_ reason: String) {
        CastDiagnostics.shared.note("\(reason), phase \(phase)")
        var report = Report(kind: .cast, message: "\(diagnosedDevice ?? "Cast « ? »") : \(reason), phase \(phase)")
        diagnosedDevice = nil
        report.lines = CastDiagnostics.shared.endSession()
        guard report.lines.count > 1 else { return } // already sent: only this closing note is left
        // A cast often ends with the network: what cannot leave now is kept for the next launch.
        Task {
            do { try await AuthService.shared.send(report, platform: "ios") } catch { PendingCastReports.shared.add(report) }
        }
    }

    /// One logger for every player, attached at the first cast and never detached: setting `loggers` while libVLC
    /// stops a cast deadlocked the main thread (watchdog kill, iPad, 2026-11-29). `CastDiagnostics` drops lines
    /// outside a cast.
    private static let castLogger = CastLogger()

    /// The AirPlay device the sound goes to, when the picture should follow (the player's view says so): it goes as
    /// AirPlay video as soon as the film plays, and comes back to the phone when the route does.
    var airPlayVideoTarget: String? {
        didSet {
            guard (airPlayVideoTarget != nil) != (oldValue != nil) else { return }
            airPlayVideoFailed = false
            if airPlayVideoTarget != nil { beginAirPlayVideoIfReady() } else { leaveAirPlayVideo("back on this device") }
        }
    }
    /// The TV refused the stream, or the film cannot be converted: the phone keeps the picture until the route changes.
    private(set) var airPlayVideoFailed = false
    /// The film plays on a TV from the phone's HLS stream: AirPlay video, or a Chromecast.
    @ObservationIgnored private var remote: (any RemoteVideoPlayback)?
    @ObservationIgnored private var lastRemoteState: AirPlayVideoPlayback.State?

    /// Needs the film open in libVLC first: its length and sound tracks come from there. Retried on every clock
    /// update: a route change that lands while libVLC still buffers must not leave the sound alone on the TV.
    func beginAirPlayVideoIfReady() {
        guard let target = airPlayVideoTarget, !airPlayVideoFailed, remote == nil, !isCasting, duration > 0,
              phase == .playing || phase == .paused || phase == .opening, currentTime > 0 || phase == .playing,
              let url = currentURL else { return }
        beginDiagnostic(device: "AirPlay « \(target) »")
        CastDiagnostics.shared.note("AirPlay video to « \(target) » at \(Int(currentTime)) s, audio track \(remoteAudioTrack.map(String.init) ?? "default"): \(url)")
        let wasPaused = phase == .paused
        player.stop()
        let playback = AirPlayVideoPlayback(source: url)
        playback.subtitle = airPlaySubtitle
        playback.onChange = { [weak self] in self?.remoteChanged() }
        remote = playback
        isOnAirPlayVideo = true
        phase = .opening
        if wasPaused { playback.pause() }
        playback.start(at: currentTime, audioTrack: remoteAudioTrack)
    }

    /// The subtitles shown in the player, for the TV: none when they are off.
    private var airPlaySubtitle: AirPlaySubtitleChoice? {
        selectedSubtitleID >= 0 ? AirPlaySubtitleChoice(track: selectedSubtitleID, file: addedSubtitle) : nil
    }

    /// The chosen sound track, unless the phone cannot convert it for a TV (TrueHD): then another one.
    private var remoteAudioTrack: Int32? {
        let chosen = selectedAudioID >= 0 ? selectedAudioID : nil
        let track = CastCompatibility.audioTrack(chosen: chosen, among: audioFormats)
        if track != chosen { CastDiagnostics.shared.note("sound track \(chosen.map(String.init) ?? "default") cannot be converted: track \(track.map(String.init) ?? "default") goes") }
        return track
    }

    private var audioFormats: [CastCompatibility.AudioTrack] {
        trackInformation.compactMap { track in
            guard track[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeAudio,
                  let id = (track[VLCMediaTracksInformationId] as? NSNumber)?.int32Value else { return nil }
            return .init(id: id, codec: Self.codec(of: track), language: track[VLCMediaTracksInformationLanguage] as? String)
        }
    }

    /// The film's picture: libVLC's codec and height.
    private var videoFormat: (codec: String, height: Int?)? {
        trackInformation.first { $0[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeVideo }
            .map { (Self.codec(of: $0), ($0[VLCMediaTracksInformationVideoHeight] as? NSNumber)?.intValue) }
    }

    /// The picture and sound as libVLC read them: what « Lire sur » checks each TV against.
    var castMedia: CastMedia? {
        guard let video = videoFormat else { return nil }
        let audio = audioFormats
        return CastMedia(codec: CastVideoCodec(fourCC: video.codec), height: video.height,
                         hasConvertibleSound: audio.isEmpty || audio.contains { CastCompatibility.canConvert(audio: $0.codec) })
    }

    /// What the TV turned out to play, kept for the next time this film or another goes to it.
    private func learnCastOutcome(played: Bool) {
        guard let media = castMedia else { return }
        learnCastDevice { played ? $0.learn(played: media) : $0.learn(refused: media) }
    }

    /// What the TV's player says it is (« Chromecast » is a 3rd generation or a Google TV).
    private func learnReceiver(of cast: ChromecastPlayback) {
        guard let agent = cast.receiverAgent, let model = castRenderer.flatMap(ChromecastFinder.shared.service(for:))?.model else { return }
        learnCastDevice { $0.learn(userAgent: agent, model: model) }
    }

    private func learnCastDevice(_ change: (inout CastDeviceProfile) -> Void) {
        guard let renderer = castRenderer, let service = ChromecastFinder.shared.service(for: renderer), let id = service.id else { return }
        CastDeviceMemory.shared.update(id: id, name: renderer.name, model: service.model, change)
    }

    /// The AirPlay screen the sound goes to, as « Lire sur » and the source list know it: by its route's id.
    static func airPlayDeviceID(_ uid: String) -> String { CastDeviceMemory.airPlayPrefix + uid }

    /// What the AirPlay screen turned out to play. Only failures the picture explains count: a conversion that
    /// failed says nothing about the TV.
    private func learnAirPlayOutcome(played: Bool) {
        guard let media = castMedia, let route = ExternalDisplay.airPlayRoute() else { return }
        CastDeviceMemory.shared.learn(id: Self.airPlayDeviceID(route.id), name: route.name, model: nil, media: media,
                                      played: played, fallback: .airPlay)
    }

    private var trackInformation: [[String: Any]] { player.media?.tracksInformation as? [[String: Any]] ?? [] }

    private static func codec(of track: [String: Any]) -> String {
        CastDiagnostics.fourCC((track[VLCMediaTracksInformationCodec] as? NSNumber)?.uint32Value ?? 0)
    }

    /// Picture in Picture can take the picture: it is drawn here, through the frame sink.
    var offersPictureInPicture: Bool { drawsThroughFrameSink && !playsElsewhere }

    #if DEBUG
    /// `PLAID_DEBUG_FRAME_SINK=1`: every 5 s, what reached the screen and what it costs, to hold against ADR 0094's
    /// thresholds on a real iPhone.
    private func probeFrameSink() {
        guard ProcessInfo.processInfo.environment["PLAID_DEBUG_FRAME_SINK"] != nil else { return }
        Task { @MainActor [weak self] in
            var last = (shown: 0, time: Date())
            while let self {
                try? await Task.sleep(for: .seconds(5))
                let stats = player.media?.statistics
                let shown = frameSink.shownFrames
                let rate = Double(shown - last.shown) / Date().timeIntervalSince(last.time)
                last = (shown, Date())
                Self.debugMark("FRAMESINK sink \(drawsThroughFrameSink) chroma \(frameSink.sourceChroma) crop \(frameSink.crop.map { "\($0.width)x\($0.height)" } ?? "-") hdr \(frameSink.hdrTransfer.map { "\($0)" } ?? "-") fps \(String(format: "%.1f", rate)) "
                    + "shown \(shown) refused \(frameSink.failedFrames) vlc lost \(stats?.lostPictures ?? 0) "
                    + "decoded \(stats?.decodedVideo ?? 0) thermal \(ProcessInfo.processInfo.thermalState.rawValue) pip \(isInPictureInPicture)")
            }
        }
    }
    #endif

    /// An HDR film's ten-bit pictures only show as HDR when the layer is told how to read them: the file's own
    /// header says. shortcut: a film whose header is silent shows as standard range; read the video stream's own
    /// parameters if such films turn up.
    private func readHDRTransfer(of url: URL) {
        frameSink.hdrTransfer = nil
        guard drawsThroughFrameSink else { return }
        Task { [weak self] in
            let transfer = await MatroskaIndexLoader.head(for: url)?.videoTransfer.flatMap(FramePixelFormat.HDRTransfer.init(matroska:))
            if let self, currentURL == url { frameSink.hdrTransfer = transfer }
        }
    }

    private static var usesFrameSink: Bool {
        #if DEBUG
        // `PLAID_DEBUG_VLC_VIEW=1`: libVLC draws into its own view as before, to compare the two on the same film.
        if ProcessInfo.processInfo.environment["PLAID_DEBUG_VLC_VIEW"] != nil { return false }
        #endif
        return true
    }

    private func leaveAirPlayVideo(_ reason: String) {
        guard remote != nil, let url = currentURL else { return }
        let resume = currentTime
        endRemoteVideo(reason)
        reopen(url, at: resume)
    }

    /// `reason` goes to the diagnostic the session sends as it ends.
    private func endRemoteVideo(_ reason: String) {
        guard let remote else { return }
        remote.stop()
        self.remote = nil
        isOnAirPlayVideo = false
        lastRemoteState = nil
        castSubtitlesNotice = nil
        endCastSession(reason)
    }

    private func remoteChanged() {
        guard let remote else { return castSubtitlesNotice = nil }
        let notice = castsWithLibVLC ? CastCompatibility.subtitlesNotCastNotice : (remote as? ChromecastPlayback)?.subtitleNotice
        if notice != castSubtitlesNotice { castSubtitlesNotice = notice }
        if remote.state != lastRemoteState {
            lastRemoteState = remote.state
            let line = "\(remote is ChromecastPlayback ? "Cast stream" : "AirPlay video") \(remote.state) film time \(Int(remote.filmTime)) \(remote.summary)"
            CastDiagnostics.shared.note(line)
            if let cast = remote as? ChromecastPlayback, remote.state == .playing {
                learnReceiver(of: cast)
                learnCastOutcome(played: true)
            }
            if remote is AirPlayVideoPlayback, remote.state == .playing { learnAirPlayOutcome(played: true) }
            #if DEBUG
            Self.debugMark(line)
            #endif
        }
        switch remote.state {
        case .starting:
            phase = .opening
        case .playing, .paused:
            currentTime = remote.filmTime
            phase = remote.state == .playing ? .playing : .paused
        case .ended:
            phase = .ended
        case .failed:
            let reason = remote.failure?.summary ?? "failed"
            if let cast = remote as? ChromecastPlayback { return castStreamFailed(cast, reason: reason) }
            switch remote.failure {
            case .playerRefused, .pictureNotTaken: learnAirPlayOutcome(played: false)
            default: break
            }
            airPlayVideoFailed = true
            leaveAirPlayVideo(reason)
        }
    }

    private func attachCastLogger() {
        let library = player.libraryInstance
        guard !(library.loggers ?? []).contains(where: { $0 === Self.castLogger }) else { return }
        library.loggers = (library.loggers ?? []) + [Self.castLogger]
    }
    #endif

    /// What a Chromecast shows while it plays; without it, the end of the source URL, an unreadable id.
    @ObservationIgnored var mediaTitle: String?
    @ObservationIgnored var mediaArtworkURL: URL?

    /// `options`: per-media libVLC options the source needs, such as the headers its server asks for.
    func open(_ url: URL, startAt seconds: Double?, options: [String] = []) {
        #if os(iOS)
        if let castRenderer {
            // The next episode goes to the same TV, the same way: libVLC's cast would show it as live.
            leaveCastStream()
            (currentURL, currentOptions, duration) = (url, options, 0)
            return send(url, to: castRenderer, at: seconds ?? 0)
        }
        // Another film, or this one again: libVLC opens it first, then it goes back to the AirPlay screen.
        endRemoteVideo("another film opened")
        #endif
        openInLibVLC(url, startAt: seconds, options: options)
    }

    #if os(iOS)
    /// Ends the film on the Chromecast but keeps its receiver app open: the next one starts at once instead of after
    /// the 7 to 13 s a TV takes to open it.
    private func leaveCastStream() {
        guard let cast = remote as? ChromecastPlayback else { return }
        CastDiagnostics.shared.note("another film opened")
        cast.stop(closingReceiver: false)
        remote = nil
        lastRemoteState = nil
    }
    #endif

    private func openInLibVLC(_ url: URL, startAt seconds: Double?, options: [String], paused: Bool = false) {
        didNotifyPlaying = false
        tracksAreKnown = false
        #if os(iOS)
        castsWithLibVLC = false
        #endif
        keptTracks = nil
        #if os(iOS)
        readHDRTransfer(of: url)
        #endif
        currentOptions = options
        currentURL = url
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=\(Self.effectiveNetworkCaching)")
        for option in options { media.addOption(option) }
        if let mediaTitle { media.metaData.title = mediaTitle }
        media.metaData.artworkURL = mediaArtworkURL
        #if DEBUG
        // `PLAID_DEBUG_MEDIA_OPTIONS=":a,:b"`: extra libVLC options, to compare settings on the same film.
        for option in (ProcessInfo.processInfo.environment["PLAID_DEBUG_MEDIA_OPTIONS"] ?? "").split(separator: ",") {
            media.addOption(String(option))
        }
        #endif
        probe.opened(at: Date())
        if let seconds, seconds > 0 { media.addOption(":start-time=\(Int(seconds))") }
        if paused { media.addOption(":start-paused") }
        currentTime = seconds ?? 0
        duration = 0
        playedSeconds = 0
        lastTimeSample = nil
        audioTracks = []
        addedSubtitle = nil
        subtitleTracks = []
        chapters = []
        subtitleDelay = 0
        videoFrameRate = nil
        phase = .opening
        player.media = media
        player.play()
    }

    /// - Parameter keepsTV: another episode follows on the same Chromecast, whose receiver app then stays open.
    func stop(keepsTV: Bool = false) {
        player.stop()
        #if os(iOS)
        if keepsTV { leaveCastStream() }
        endRemoteVideo("player closed")
        if isCasting { endCastSession(keepsTV ? "next episode" : "player closed") }
        #endif
        phase = .idle
    }

    func togglePlayPause() {
        #if DEBUG
        Self.debugMark("USER toggle: isPlaying \(player.isPlaying) state \(player.state.rawValue) clock \(currentTime)")
        #endif
        #if os(iOS)
        if remote != nil { return phase == .playing ? pause() : play() }
        #endif
        guard player.isPlaying else { return play() }
        resumeRequested = false
        // libVLC may never report "paused" when the resync seek follows at once: the tap is the truth.
        if phase == .playing { phase = .paused }
        player.pause()
        // libVLC's iOS and tvOS audio output flushes its buffer on pause ("we lose 1-2 sec of audio when resuming",
        // audiounit_ios.m): the picture restarted at once and the sound a second or two later. Seeking to the current
        // position while paused reloads both, so they restart together.
        if player.isSeekable { player.time = player.time }
    }

    /// The button follows the viewer's tap at once: after the resync seek made while paused, libVLC reloads for up to
    /// a few seconds before it reports "playing", and may report "paused" once more meanwhile.
    func play() {
        #if os(iOS)
        noteFromPhone("play")
        if let remote {
            phase = .playing
            return remote.play()
        }
        #endif
        resumeRequested = true
        if phase == .paused { phase = .playing }
        player.play()
    }

    func pause() {
        #if os(iOS)
        noteFromPhone("pause")
        if let remote {
            phase = .paused
            return remote.pause()
        }
        #endif
        guard player.isPlaying else { return }
        resumeRequested = false
        // libVLC may never report "paused" when the resync seek follows at once: the tap is the truth.
        if phase == .playing { phase = .paused }
        player.pause()
    }

    /// Whether `seek(to:)` can move: a source without byte ranges cannot, and must be opened again at the position.
    var canSeek: Bool {
        #if os(iOS)
        if remote != nil { return true }
        #endif
        return player.isSeekable
    }

    func seek(to seconds: Double) {
        #if os(iOS)
        noteFromPhone("seek to \(Int(seconds)) s")
        if let remote {
            currentTime = max(0, min(seconds, max(duration - 1, 0)))
            #if DEBUG
            Self.debugMark("AIRPLAY VIDEO seek to \(Int(currentTime))")
            #endif
            return remote.seek(to: currentTime, audioTrack: remoteAudioTrack)
        }
        #endif
        guard player.isSeekable else { return }
        let target = max(0, min(seconds, max(duration - 1, 0)))
        #if DEBUG
        Self.debugMark("SEEK to \(target) from \(currentTime)")
        #endif
        probe.clockInterrupted()
        player.time = VLCTime(int: Int32(target * 1000))
        currentTime = target
    }

    /// libVLC switches tracks on the fly: the new audio decoder starts a second or two after the picture (silence),
    /// and an embedded subtitle only shows from its next line. Seeking to the current position flushes the decoders, so
    /// both come back in sync at once. (A fixed 350 ms pause-and-resume used to restart playback before the new audio
    /// was ready, and restarted it even when the viewer had paused meanwhile.)
    func selectAudio(_ id: Int32) {
        #if DEBUG
        Self.debugMark("AUDIO TRACK \(id)")
        #endif
        selectedAudioID = id
        #if os(iOS)
        // The conversion carries one sound track: another one means converting again from here.
        if let remote { return remote.start(at: currentTime, audioTrack: remoteAudioTrack) }
        if castsWithLibVLC, let url = currentURL { return castAgainWithLibVLC(url, audioTrack: id) }
        #endif
        player.currentAudioTrackIndex = id
        if resyncsAfterTrackChange { resyncAtCurrentPosition() }
    }

    /// Whether a track change seeks to the current position afterwards. Debug builds compare both with
    /// `PLAID_DEBUG_TRACK_RESYNC=0`.
    private var resyncsAfterTrackChange: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PLAID_DEBUG_TRACK_RESYNC"] == "0" { return false }
        #endif
        return true
    }

    func selectSubtitle(_ id: Int32) {
        #if DEBUG
        Self.debugMark("SUBTITLE TRACK \(id)")
        #endif
        #if os(iOS)
        // On an AirPlay TV the stream carries the one chosen subtitle track: another one means sending it again from here.
        if let airPlay = remote as? AirPlayVideoPlayback {
            selectedSubtitleID = id
            airPlay.subtitle = airPlaySubtitle
            return airPlay.start(at: currentTime, audioTrack: remoteAudioTrack)
        }
        // A Chromecast's whole-film stream carries it the same way.
        if let chromecast = remote as? ChromecastPlayback {
            selectedSubtitleID = id
            return chromecast.change(subtitle: airPlaySubtitle, at: currentTime, audioTrack: remoteAudioTrack)
        }
        // libVLC's own cast carries no subtitle track: choosing one only made it load the film again and fail on the
        // track (`errors with codec subt`, a tester's report).
        if castsWithLibVLC, id >= 0 { return }
        #endif
        player.currentVideoSubTitleIndex = id
        selectedSubtitleID = id
        // Turning subtitles off needs no resync.
        if id >= 0, resyncsAfterTrackChange { resyncAtCurrentPosition() }
    }

    /// An extension's subtitle file, added as one more track and shown at once.
    func addSubtitle(_ url: URL) {
        addedSubtitle = url
        player.addPlaybackSlave(url, type: .subtitle, enforce: true)
    }

    /// No resync: libVLC applies the offset to the next line it shows.
    func setSubtitleDelay(_ seconds: Double) {
        subtitleDelay = seconds
        player.currentVideoSubTitleDelay = SubtitleDelay.microseconds(seconds)
    }

    /// Raises the subtitles by `points` of the screen (0 puts them back), the picture staying where it is.
    func liftSubtitles(by points: CGFloat) {
        let selector = NSSelectorFromString("playerInstance") // VLCMediaPlayer+Internal.h, not in the public headers
        guard player.responds(to: selector) else { return }
        typealias Getter = @convention(c) (AnyObject, Selector) -> UnsafeMutableRawPointer?
        let instance = unsafeBitCast(player.method(for: selector), to: Getter.self)(player, selector)
        guard let instance else { return }
        // libVLC counts display pixels: a 4K screen has two per point.
        SubtitleMargin.set(Int((points * videoView.traitCollection.displayScale).rounded()), on: instance)
    }

    private var resyncPending = false

    /// One seek for changes made together (the default audio and subtitles at start). The later of libVLC's time and
    /// ours, so a resume position read before libVLC reports its clock is never lost.
    /// A seek makes libVLC reload the stream and decode again from the previous keyframe: measured at 0.65 s on a local
    /// file and 1.8 s on a 4K stream, picture frozen. Worth it for a viewer's change in the middle of a film, never for
    /// the defaults applied as it starts.
    nonisolated static func shouldResync(playedSeconds: Double) -> Bool { playedSeconds >= 3 }

    private func resyncAtCurrentPosition() {
        guard player.media != nil, !resyncPending, Self.shouldResync(playedSeconds: playedSeconds) else { return }
        resyncPending = true
        Task { @MainActor in
            resyncPending = false
            seek(to: max(Double(player.time.intValue) / 1000, currentTime))
        }
    }

    private func readChapters() {
        let descriptions = player.chapterDescriptions(ofTitle: player.currentTitleIndex) as? [[String: Any]] ?? []
        chapters = descriptions.compactMap { chapter in
            guard let offset = (chapter[VLCChapterDescriptionTimeOffset] as? NSNumber)?.doubleValue else { return nil }
            return UpNext.Chapter(name: chapter[VLCChapterDescriptionName] as? String ?? "", start: offset / 1000)
        }
    }

    /// The same film again in libVLC, back from Apple's player, with the sound and subtitles the viewer had.
    private func reopen(_ url: URL, at seconds: Double) {
        let kept = KeptTracks(audio: selectedAudioID, subtitle: selectedSubtitleID, added: addedSubtitle)
        open(url, startAt: seconds, options: currentOptions)
        keptTracks = kept
    }

    private func restoreKeptTracks() {
        guard let kept = keptTracks else { return }
        keptTracks = nil
        if kept.audio != selectedAudioID, audioTracks.contains(where: { $0.id == kept.audio }) { selectAudio(kept.audio) }
        if let added = kept.added { return addSubtitle(added) }
        if kept.subtitle != selectedSubtitleID { selectSubtitle(kept.subtitle) }
    }

    private func refreshTracks() {
        // @Observable notifies on every assignment, even of an equal value: only publish real changes.
        let metadata = Self.trackMetadataMap(from: player.media?.tracksInformation)
        let audio = Self.tracks(names: player.audioTrackNames, indexes: player.audioTrackIndexes, metadata: metadata)
        let subtitles = Self.tracks(names: player.videoSubTitlesNames, indexes: player.videoSubTitlesIndexes, metadata: metadata)
        if audio != audioTracks { audioTracks = audio }
        if subtitles != subtitleTracks { subtitleTracks = subtitles }
        if selectedAudioID != player.currentAudioTrackIndex { selectedAudioID = player.currentAudioTrackIndex }
        if selectedSubtitleID != player.currentVideoSubTitleIndex { selectedSubtitleID = player.currentVideoSubTitleIndex }
        let rate = Self.frameRate(from: player.media?.tracksInformation)
        if rate != videoFrameRate { videoFrameRate = rate }
    }

    /// The video track's rate, from libVLC's numerator and denominator (24000/1001 = 23.976).
    nonisolated static func frameRate(from info: [Any]?) -> Double? {
        let video = (info as? [[String: Any]])?.first { $0[VLCMediaTracksInformationType] as? String == VLCMediaTracksInformationTypeVideo }
        guard let numerator = (video?[VLCMediaTracksInformationFrameRate] as? NSNumber)?.doubleValue,
              let denominator = (video?[VLCMediaTracksInformationFrameRateDenominator] as? NSNumber)?.doubleValue,
              numerator > 0, denominator > 0 else { return nil }
        return numerator / denominator
    }

    private static func trackMetadataMap(from info: [Any]?) -> [Int32: (language: String?, description: String?)] {
        guard let dicts = info as? [[String: Any]] else { return [:] }
        var map: [Int32: (language: String?, description: String?)] = [:]
        for dict in dicts {
            guard let id = (dict[VLCMediaTracksInformationId] as? NSNumber)?.int32Value else { continue }
            let lang = dict[VLCMediaTracksInformationLanguage] as? String
            let desc = dict[VLCMediaTracksInformationDescription] as? String
            map[id] = (lang, desc)
        }
        return map
    }

    private static func tracks(
        names: [Any],
        indexes: [Any],
        metadata: [Int32: (language: String?, description: String?)]
    ) -> [MediaTrack] {
        zip(indexes, names).compactMap { index, name in
            guard let id = (index as? NSNumber)?.int32Value, var finalName = name as? String else { return nil }
            // Si VLC n'a pas inclus la langue entre crochets, enrichir depuis tracksInformation
            if id >= 0, finalName.range(of: #"\[[^\]]+\]\s*$"#, options: .regularExpression) == nil,
               let langRaw = metadata[id]?.language,
               let localized = TrackDisplay.localizedLanguageName(langRaw) {
                finalName = "\(finalName) - [\(localized)]"
            }
            return MediaTrack(id: id, name: finalName)
        }
    }

    fileprivate func stateChanged() {
        // libVLC was stopped for AirPlay video or a Chromecast stream: what it still reports is not the film's state.
        guard !isOnRemoteVideo else { return }
        #if DEBUG
        Self.debugMark("STATE \(player.state.rawValue) (1 opening, 2 buffering, 5 playing, 6 paused) clock \(currentTime)")
        #endif
        switch player.state {
        case .opening, .buffering:
            if phase == .idle { phase = .opening }
        case .playing:
            phase = .playing
            markPlaying()
        case .paused:
            // A stale "paused" after the viewer asked to resume must not flip the button back.
            if !resumeRequested { phase = .paused }
            probe.clockInterrupted()
        case .ended:
            phase = .ended
        case .error:
            phase = .failed
        case .esAdded:
            refreshTracks()
            // Tracks are announced one by one within a few tens of ms: choose the defaults once all are known,
            // before the first picture, when picking a track costs nothing.
            tracksKnownTask?.cancel()
            tracksKnownTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
                readChapters()
                onTracksKnown?()
                tracksAreKnown = true
            }
        case .stopped:
            break
        @unknown default:
            break
        }
    }

    fileprivate func timeChanged() {
        guard !isOnRemoteVideo else { return }
        measure()
        #if os(iOS)
        beginAirPlayVideoIfReady()
        #endif
        let seconds = Double(player.time.intValue) / 1000
        var advanced = false
        if let lastTimeSample, seconds > lastTimeSample, seconds - lastTimeSample < 5 {
            playedSeconds += seconds - lastTimeSample
            advanced = true
        }
        lastTimeSample = seconds
        currentTime = seconds
        if let length = player.media?.length.intValue, length > 0, duration != Double(length) / 1000 {
            duration = Double(length) / 1000
        }
        if phase == .opening {
            phase = .playing
            markPlaying()
        }
        // After the resync seek made while paused, libVLC can report "paused" once more after playback has resumed:
        // a clock that advances while it plays is the truth, or the button kept showing "play".
        if phase == .paused, resumeRequested, advanced, player.isPlaying { phase = .playing }
    }

    /// Feeds the probe and, in debug builds, prints its findings (never the stream URL: it embeds a key).
    private func measure() {
        let hadStarted = probe.startup != nil
        let stall = probe.tick(at: Date())
        #if DEBUG
        if !hadStarted, let startup = probe.startup {
            print("[probe] caching=\(Self.effectiveNetworkCaching) startup=\(String(format: "%.2f", startup))s")
        }
        if let stall {
            print("[probe] caching=\(Self.effectiveNetworkCaching) stall=\(String(format: "%.2f", stall))s total=\(probe.stalls)")
        }
        #endif
    }

    /// First moment the media is really playing (VLC says so, or its clock starts moving): tracks are known.
    private func markPlaying() {
        refreshTracks()
        guard !didNotifyPlaying else { return }
        didNotifyPlaying = true
        restoreKeptTracks()
        // Also here: libVLC may report neither `.esAdded` nor `.playing` (seen: only `.buffering`), and the chapters
        // then stayed empty, so the credits card always fell back to its guess (ADR 0064).
        if chapters.isEmpty { readChapters() }
        #if DEBUG
        runDebugPauseScript()
        #endif
        onPlaying?()
        #if os(iOS)
        beginAirPlayVideoIfReady()
        #endif
    }
}

extension VLCPlayerEngine: VLCMediaPlayerDelegate {
    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor in self.stateChanged() }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor in self.timeChanged() }
    }
}

#if os(iOS)
/// Hands libVLC's lines to `CastDiagnostics`, which keeps the cast ones. libVLC calls it on its own threads.
final class CastLogger: NSObject, VLCLogging {
    var level: VLCLogLevel

    init(level: VLCLogLevel = .debug) {
        self.level = level
    }

    func handleMessage(_ message: String, logLevel level: VLCLogLevel, context: VLCLogContext?) {
        CastDiagnostics.shared.record(module: context?.module ?? "?", level: Int(level.rawValue), message: message)
    }
}
#endif
