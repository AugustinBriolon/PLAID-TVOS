import Foundation

/// The converted film on disk, shared by the conversion that writes it and the server that hands it to the TV.
/// Both run on their own threads: one lock, which also makes the conversion wait when it is far enough ahead.
final class AirPlayVideoStore: @unchecked Sendable {
    enum Answer {
        case text(Data, contentType: String)
        case file(URL, contentType: String)
    }

    static let playlistName = "index.m3u8"

    let directory: URL
    private let state = NSCondition()
    private var window = HLSWindow()
    private var isCancelled = false

    private static let directoryPrefix = "airplay-"

    /// One film is sent at a time: whatever an earlier session left (the app was killed while sending) goes first.
    init() throws {
        let temporary = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? [] where name.hasPrefix(Self.directoryPrefix) {
            try? FileManager.default.removeItem(at: temporary.appendingPathComponent(name))
        }
        directory = temporary.appendingPathComponent(Self.directoryPrefix + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func writeHeader(_ header: Data) throws {
        try header.write(to: directory.appendingPathComponent(HLSPlaylist.headerName))
    }

    func add(_ segment: HLSSegmenter.Segment) throws {
        try segment.data.write(to: directory.appendingPathComponent(HLSPlaylist.segmentName(segment.index)))
        state.withLock { window.add(index: segment.index, duration: segment.duration) }
    }

    func finish() {
        state.withLock { window.finish() }
    }

    /// Blocks the conversion while enough is ready ahead of the TV. False once the session is over.
    func waitForRoomAhead() -> Bool {
        state.withLock {
            while !window.hasRoomAhead, !isCancelled { state.wait() }
            return !isCancelled
        }
    }

    func cancel() {
        state.withLock {
            isCancelled = true
            state.broadcast()
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// What to send for a file name of the playlist; nil for anything else.
    func answer(for name: String) -> Answer? {
        if name == Self.playlistName {
            return .text(Data(state.withLock { window.playlist }.utf8), contentType: "application/vnd.apple.mpegurl")
        }
        if name == HLSPlaylist.headerName {
            return .file(directory.appendingPathComponent(name), contentType: "video/mp4")
        }
        guard name.hasPrefix("segment"), name.hasSuffix(".m4s"), let index = Int(name.dropFirst(7).dropLast(4)) else { return nil }
        let expired = state.withLock {
            defer { state.broadcast() }
            return window.requested(index)
        }
        for old in expired {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(HLSPlaylist.segmentName(old)))
        }
        return .file(directory.appendingPathComponent(name), contentType: "video/iso.segment")
    }
}
