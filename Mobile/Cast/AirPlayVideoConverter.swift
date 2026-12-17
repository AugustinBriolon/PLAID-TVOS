import AVFoundation
import Foundation
import MobileVLCKit

/// Converts a film for AirPlay video while it plays: a second, hidden libVLC player rewraps the Matroska file as
/// fragmented MP4 (the picture untouched, the sound as AAC) into a pipe, read here and cut into HLS segments.
/// A pipe, not a file: the conversion then waits by itself when the store has enough ahead of the TV.
final class AirPlayVideoConverter: @unchecked Sendable {
    /// What to convert: from a second of the film, or from a segment of its plan, whose cuts it then follows.
    struct Job {
        var source: URL
        var audioTrack: Int32?
        var startTime = 0.0
        var firstSegment: Int?
        /// 6 for 5.1 AAC, 2 for a device that decodes stereo AAC only (a Chromecast up to the 3rd generation).
        var audioChannels = 6
    }

    /// libVLC writes the stream's header once it has waited this long (in film time, milliseconds) for every track,
    /// and leaves out for good one that shows up later ("cannot add a new stream"). The converted sound always shows
    /// up after the picture: the default 1.5 s lost it whenever it started late. Only an instance option sets it.
    ///
    /// `reset-ts` with the muxer's `frag_discont` keeps sound and picture in sync: without them the MP4 muxer starts
    /// each track at zero on its own, and a sound that begins 2 s after the picture played 2 s early (measured with
    /// a beep film; with them, 5 to 20 ms off, at the start and after a mid-film start).
    private static let library: VLCLibrary = {
        let library = VLCLibrary(options: ["--sout-mux-caching=5000", "--sout-avformat-reset-ts"])
        // Warnings and errors only: the muxer's debug lines would push the useful ones out of the 300 a report keeps.
        // Set once, before any conversion: changing `loggers` while libVLC stops froze the app (ADR 0060).
        library.loggers = [CastLogger(level: .warning)]
        #if DEBUG
        // `PLAID_VLC_LOG=console`: libVLC's log of the conversions, as for the player's own instance.
        if ProcessInfo.processInfo.environment["PLAID_VLC_LOG"] == "console" {
            let logger = VLCConsoleLogger()
            logger.level = .debug
            library.loggers = (library.loggers ?? []) + [logger]
        }
        #endif
        return library
    }()

    private let store: AirPlayVideoStore
    private let run: Int
    private let pipe: URL
    private var player: VLCMediaPlayer?
    private var endObserver: NSObjectProtocol?

    /// - Parameter run: the store's name for this conversion; what a replaced one still writes is dropped.
    init(store: AirPlayVideoStore, run: Int) {
        self.store = store
        self.run = run
        pipe = store.directory.appendingPathComponent("stream-\(run).pipe")
    }

    /// - Parameter onFirstSegment: called once, on the reading thread, when there is something to play.
    @MainActor
    func start(_ job: Job, onFirstSegment: @escaping @Sendable () -> Void) throws {
        guard mkfifo(pipe.path, 0o600) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        let start = job.firstSegment.flatMap { store.plan?.segments[$0].start } ?? job.startTime
        // A planned conversion starts one keyframe early (see `FragmentedMP4Reader.Anchor`).
        let earlier = job.firstSegment == nil ? nil : store.plan?.keyframe(before: start)
        let anchor = job.firstSegment == nil ? nil : FragmentedMP4Reader.Anchor(time: start, startedAt: earlier)
        let seek = earlier ?? start
        // libVLC takes the phone's sound output latency off the sound's timestamps, up to a second, even when it only
        // converts: measured 1.00 s with the sound on an AirPlay TV (which reports 2 s), the sound a second early on it.
        let soundDelay = min(max(AVAudioSession.sharedInstance().outputLatency, 0), Self.libVLCLatencyCap)
        Thread.detachNewThread { [self] in read(job, anchor: anchor, soundDelay: soundDelay, onFirstSegment: onFirstSegment) }
        let media = VLCMedia(url: job.source)
        // `avformat{mux=mp4}`: the only libVLC muxer whose output Apple's players take (its own `mp4frag` is refused,
        // `mux=hls` crashes). 5.1 AAC, the layout checked on a Samsung TV, unless the device takes stereo only.
        // shortcut: follow the source's channels once stereo and 7.1 films are tested.
        let channels = job.audioChannels == 2 ? 2 : 6
        media.addOption(":sout=#transcode{acodec=mp4a,ab=\(channels == 2 ? 192 : 384),channels=\(channels)}:std{access=file,mux=avformat{mux=mp4,options={movflags=frag_keyframe+empty_moov+default_base_moof+frag_discont}},dst=\(pipe.path)}")
        // A planned start is a keyframe the file lists: libVLC opens exactly there (a hair later, or rounding picks
        // the keyframe before).
        if seek > 0 { media.addOption(":start-time=\(String(format: "%.3f", seek + (job.firstSegment == nil ? 0 : 0.005)))") }
        // One sound track: the one chosen in the player (libVLC's id), else the file's default. libVLC otherwise sent
        // every language, and Apple players took the first one, which need not be the one chosen.
        media.addOption(":no-sout-all")
        if let audioTrack = job.audioTrack { media.addOption(":audio-track-id=\(audioTrack)") }
        let player = VLCMediaPlayer(library: Self.library)
        player.media = media
        // At the film's end libVLC keeps the pipe open until it is stopped: the reading thread would never see the end
        // and the film's last segment never reached the TV (a 404, and an error instead of « finished »).
        endObserver = NotificationCenter.default.addObserver(forName: NSNotification.Name("VLCMediaPlayerStateChanged"),
                                                             object: player, queue: .main) { [weak self] _ in
            guard let self, let player = self.player, player.state == .ended || player.state == .error else { return }
            self.stop()
        }
        player.play()
        self.player = player
    }

    /// Ends the conversion and frees the pipe. libVLC's stop waits for its threads: never on the main thread.
    /// The store must have replaced or cancelled this run first, or libVLC blocks on a pipe nobody reads.
    func stop() {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        let player = player
        self.player = nil
        DispatchQueue.global(qos: .utility).async { player?.stop() }
    }

    /// libVLC's iOS sound output: « VLC can't handle this device latency, lowering it to 1000000 ».
    private static let libVLCLatencyCap: TimeInterval = 1

    private func read(_ job: Job, anchor: FragmentedMP4Reader.Anchor?, soundDelay: TimeInterval,
                      onFirstSegment: @escaping @Sendable () -> Void) {
        guard let input = FileHandle(forReadingAtPath: pipe.path) else { return }
        // A planned conversion keeps the film's clock (libVLC counts from zero after a seek) and the plan's cuts.
        var reader = FragmentedMP4Reader(anchor: anchor, frameDuration: anchor == nil ? nil : store.plan?.frameDuration,
                                         soundDelay: soundDelay)
        var segmenter = job.firstSegment.flatMap { first in store.plan.map { HLSSegmenter(plan: $0, from: first) } } ?? HLSSegmenter()
        var isOpen = true
        var hasSegment = false
        // After it is replaced or cancelled the pipe is still read to its end, and dropped: libVLC blocked on a full
        // pipe cannot stop.
        while let bytes = try? input.read(upToCount: 1 << 20), !bytes.isEmpty {
            guard isOpen, let pieces = try? reader.append(bytes) else { isOpen = false; continue }
            for piece in pieces {
                guard let segment = keep(piece, in: &segmenter) else { continue }
                isOpen = store.waitForRoomAhead(run: run) && store.add(segment, run: run)
                if !isOpen { break }
                if !hasSegment { hasSegment = true; onFirstSegment() }
            }
        }
        if isOpen, let last = segmenter.finish() { _ = store.add(last, run: run) }
        store.finish(run: run)
        try? FileManager.default.removeItem(at: pipe)
    }

    /// Writes the header, or returns the segment a fragment closes.
    private func keep(_ piece: FragmentedMP4Reader.Piece, in segmenter: inout HLSSegmenter) -> HLSSegmenter.Segment? {
        switch piece {
        case .header(let header):
            // The running conversion writes the same one: two writers could hand the TV half a header.
            if run != AirPlayVideoStore.firstSegmentRun { try? store.writeHeader(header) }
            return nil
        case .fragment(let fragment):
            return segmenter.add(fragment)
        }
    }
}
