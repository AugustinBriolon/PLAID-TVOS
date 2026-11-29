import Foundation
import MobileVLCKit

/// Converts a film for AirPlay video while it plays: a second, hidden libVLC player rewraps the Matroska file as
/// fragmented MP4 (the picture untouched, the sound as AAC) into a pipe, read here and cut into HLS segments.
/// A pipe, not a file: the conversion then waits by itself when the store has enough ahead of the TV.
final class AirPlayVideoConverter: @unchecked Sendable {
    private let store: AirPlayVideoStore
    private let pipe: URL
    private var player: VLCMediaPlayer?

    init(store: AirPlayVideoStore) {
        self.store = store
        pipe = store.directory.appendingPathComponent("stream.pipe")
    }

    /// - Parameter onFirstSegment: called once, on the reading thread, when the playlist has something to play.
    @MainActor
    func start(source: URL, at seconds: Double, audioTrack: Int32?, onFirstSegment: @escaping @Sendable () -> Void) throws {
        guard mkfifo(pipe.path, 0o600) == 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        Thread.detachNewThread { [self] in read(onFirstSegment: onFirstSegment) }
        let media = VLCMedia(url: source)
        // `avformat{mux=mp4}`: the only libVLC muxer whose output Apple's players take (its own `mp4frag` is refused,
        // `mux=hls` crashes). shortcut: always 5.1 AAC, the layout checked on a Samsung TV; follow the source's
        // channels once stereo and 7.1 films are tested.
        media.addOption(":sout=#transcode{acodec=mp4a,ab=384,channels=6}:std{access=file,mux=avformat{mux=mp4,options={movflags=frag_keyframe+empty_moov+default_base_moof}},dst=\(pipe.path)}")
        if seconds > 0 { media.addOption(":start-time=\(Int(seconds))") }
        // The sound track chosen in the player (libVLC's id); without it libVLC sends the file's default one.
        if let audioTrack { media.addOption(":audio-track-id=\(audioTrack)") }
        let player = VLCMediaPlayer()
        player.media = media
        player.play()
        self.player = player
    }

    /// Ends the conversion and frees the pipe. libVLC's stop waits for its threads: never on the main thread.
    func stop() {
        store.cancel()
        let player = player
        self.player = nil
        DispatchQueue.global(qos: .utility).async { player?.stop() }
    }

    private func read(onFirstSegment: @escaping @Sendable () -> Void) {
        guard let input = FileHandle(forReadingAtPath: pipe.path) else { return }
        var reader = FragmentedMP4Reader()
        var segmenter = HLSSegmenter()
        var isOpen = true
        var hasSegment = false
        // After a cancel the pipe is still read to its end, and dropped: libVLC blocked on a full pipe cannot stop.
        while let bytes = try? input.read(upToCount: 1 << 20), !bytes.isEmpty {
            guard isOpen, let pieces = try? reader.append(bytes) else { isOpen = false; continue }
            for piece in pieces {
                guard let segment = keep(piece, in: &segmenter) else { continue }
                if !hasSegment { hasSegment = true; onFirstSegment() }
                isOpen = store.waitForRoomAhead() && (try? store.add(segment)) != nil
                if !isOpen { break }
            }
        }
        if isOpen, let last = segmenter.finish() { try? store.add(last) }
        store.finish()
    }

    /// Writes the header, or returns the segment a fragment closes.
    private func keep(_ piece: FragmentedMP4Reader.Piece, in segmenter: inout HLSSegmenter) -> HLSSegmenter.Segment? {
        switch piece {
        case .header(let header):
            try? store.writeHeader(header)
            return nil
        case .fragment(let fragment):
            return segmenter.add(fragment)
        }
    }
}
