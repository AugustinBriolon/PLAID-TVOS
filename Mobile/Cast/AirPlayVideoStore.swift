import Foundation

/// The converted film on disk, shared by the conversions that write it and the server that hands it to the TV.
/// They run on their own threads: one lock, which also makes a conversion wait when it is far enough ahead, and a
/// request wait for a segment being made.
///
/// With a plan (`HLSPlan`) the TV has the whole film's playlist and asks for any segment: one that is neither on
/// disk nor about to be made restarts the conversion there. Without one (a file whose keyframes are not listed) the
/// playlist grows as the film is converted from where it was started.
final class AirPlayVideoStore: @unchecked Sendable {
    enum Answer {
        case text(Data, contentType: String)
        case file(URL, contentType: String)
    }

    static let playlistName = "index.m3u8"

    let directory: URL
    let plan: HLSPlan?
    /// Asks for a conversion from that segment; `run` names it in `add` and `waitForRoomAhead`. Set before serving.
    var onRestart: (@Sendable (_ segment: Int, _ run: Int) -> Void)?

    private let state = NSCondition()
    private let limits = HLSWindow.Limits()
    private var window = HLSWindow()
    private var isCancelled = false
    private var hasHeader = false
    private var run = 0
    /// Planned mode: the segments on disk, the next one the running conversion will make, the newest the TV asked for.
    private var ready: Set<Int> = []
    private var nextToConvert: Int?
    private var newestRequested = 0
    private var startPosition: Double?
    /// The stream's codecs, read from its header (`MP4Codecs`): a master playlist names them.
    var codecs: String? { state.withLock { headerCodecs } }
    private var headerCodecs: String?
    /// The first segment is being made on its own (`serveFirstSegment`): a request for it waits.
    private var isMakingFirstSegment = false

    private static let directoryPrefix = "airplay-"
    /// How long a request waits for a segment (a restart on a slow link takes a while) before the TV gets a 404.
    private static let segmentWait: TimeInterval = 25
    /// A segment this close after the one being made is worth waiting for; further away, converting again is faster.
    private static let nearAhead = 3
    /// The conversion that makes the first segment alone, beside the running one (those count from 1).
    static let firstSegmentRun = -1

    /// One film is sent at a time: whatever an earlier session left (the app was killed while sending) goes first.
    init(plan: HLSPlan?) throws {
        self.plan = plan
        let temporary = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? [] where name.hasPrefix(Self.directoryPrefix) {
            try? FileManager.default.removeItem(at: temporary.appendingPathComponent(name))
        }
        directory = temporary.appendingPathComponent(Self.directoryPrefix + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    // MARK: - Written by a conversion

    func writeHeader(_ header: Data) throws {
        try header.write(to: file(HLSPlaylist.headerName))
        let codecs = MP4Codecs.names(header: header)
        state.withLock {
            headerCodecs = codecs
            hasHeader = true
            state.broadcast()
        }
    }

    /// False when `run` was replaced by a newer conversion, or the session is over: its segment is dropped.
    func add(_ segment: HLSSegmenter.Segment, run: Int) -> Bool {
        guard run != Self.firstSegmentRun else { return addFirstSegment(segment) }
        guard state.withLock({ run == self.run && !isCancelled }) else { return false }
        guard (try? segment.data.write(to: file(HLSPlaylist.segmentName(segment.index)))) != nil else { return false }
        state.withLock {
            window.add(index: segment.index, duration: segment.duration)
            ready.insert(segment.index)
            nextToConvert = segment.index + 1
            state.broadcast()
        }
        return true
    }

    /// True once: the conversion then gets its first-segment call, which stops it.
    private func addFirstSegment(_ segment: HLSSegmenter.Segment) -> Bool {
        guard segment.index == 0, (try? segment.data.write(to: file(HLSPlaylist.segmentName(0)), options: .atomic)) != nil else { return false }
        state.withLock {
            isMakingFirstSegment = false
            ready.insert(0)
            state.broadcast()
        }
        return true
    }

    func finish(run: Int) {
        state.withLock {
            if run == Self.firstSegmentRun {
                isMakingFirstSegment = false
                state.broadcast()
            }
            guard run == self.run else { return }
            window.finish()
            nextToConvert = nil
            state.broadcast()
        }
    }

    /// Blocks a conversion while enough is ready ahead of the TV. False once it was replaced or the session is over.
    func waitForRoomAhead(run: Int) -> Bool {
        state.withLock {
            // One segment is all that conversion is for: it went on converting the whole film into nothing, downloading it
            // and filling the phone's memory (memory warnings in a cast report, 2026-12-17).
            if run == Self.firstSegmentRun { return !isCancelled && !ready.contains(0) }
            while run == self.run, !isCancelled, !hasRoomAhead { state.wait() }
            return run == self.run && !isCancelled
        }
    }

    private var hasRoomAhead: Bool {
        guard plan != nil else { return window.hasRoomAhead }
        return (nextToConvert ?? 0) - newestRequested <= limits.ahead
    }

    // MARK: - Asked by the session

    /// Starts converting at `segment` (planned mode), before the TV asks for anything.
    func prepare(_ segment: Int) {
        let restart = state.withLock {
            newestRequested = segment
            return beginRun(at: segment)
        }
        onRestart?(segment, restart)
    }

    /// The first segment is coming from a conversion of its own: a Chromecast reads it before any other, wherever the
    /// film starts, to learn the stream's clock. Converting there on demand threw away what was ready at the start
    /// position (1 to 4 s lost, measured in testers' reports).
    func expectFirstSegment() {
        state.withLock { isMakingFirstSegment = true }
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

    /// Where the player that loads the playlist next begins, written into it (whole film only).
    func setStart(_ seconds: Double?) {
        state.withLock { startPosition = seconds }
    }

    // MARK: - Asked by the TV

    /// What to send for a file name of the playlist; nil for anything else, or a segment that never came.
    func answer(for name: String) -> Answer? {
        if name == Self.playlistName {
            let text = state.withLock { plan?.playlist(start: startPosition) ?? window.playlist }
            return .text(Data(text.utf8), contentType: "application/vnd.apple.mpegurl")
        }
        if name == HLSPlaylist.headerName {
            return wait(until: { hasHeader }) ? .file(file(name), contentType: "video/mp4") : nil
        }
        guard name.hasPrefix("segment"), name.hasSuffix(".m4s"), let index = Int(name.dropFirst(7).dropLast(4)) else { return nil }
        if plan == nil {
            let expired = state.withLock {
                defer { state.broadcast() }
                return window.requested(index)
            }
            expired.forEach { try? FileManager.default.removeItem(at: file(HLSPlaylist.segmentName($0))) }
            return .file(file(name), contentType: "video/iso.segment")
        }
        // A name past the film's end is a 404, never a conversion: the plan has no such segment to start from.
        guard let plan, plan.segments.indices.contains(index) else { return nil }
        return plannedSegment(index) ? .file(file(name), contentType: "video/iso.segment") : nil
    }

    /// Makes sure segment `index` of the plan is on disk, restarting the conversion there if it is not coming.
    private func plannedSegment(_ index: Int) -> Bool {
        let restart: Int? = state.withLock {
            if index == 0, isMakingFirstSegment || ready.contains(0) { return nil }
            newestRequested = index
            removeSegments(ready.filter { $0 != 0 && ($0 < index - limits.behind || $0 > index + limits.ahead + Self.nearAhead) })
            state.broadcast()
            if ready.contains(index) { return nil }
            if let nextToConvert, index >= nextToConvert, index <= nextToConvert + Self.nearAhead { return nil }
            return beginRun(at: index)
        }
        if let restart {
            Self.debugLog("segment \(index) is not coming: conversion \(restart) starts there")
            CastDiagnostics.shared.note("stream: segment \(index) is not coming, conversion \(restart) starts there")
            onRestart?(index, restart)
        }
        // A first segment whose own conversion failed: a 404 at once, and the TV's next try converts it as any other.
        let came = wait(until: { ready.contains(index) || (index == 0 && nextToConvert != 0 && !isMakingFirstSegment) })
            && state.withLock { ready.contains(index) }
        if !came { Self.debugLog("segment \(index) never came: 404") }
        return came
    }

    /// Debug builds say why the TV waited or got nothing; never a link (they embed a key).
    private static func debugLog(_ line: String) {
        #if DEBUG
        FileHandle.standardError.write(Data("AIRPLAYVIDEO store: \(line)\n".utf8))
        #endif
    }

    /// Call with the lock held.
    private func beginRun(at segment: Int) -> Int {
        run += 1
        nextToConvert = segment
        state.broadcast()
        return run
    }

    /// Call with the lock held.
    private func removeSegments(_ indexes: some Collection<Int>) {
        for index in indexes {
            ready.remove(index)
            try? FileManager.default.removeItem(at: file(HLSPlaylist.segmentName(index)))
        }
    }

    private func wait(until isTrue: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(Self.segmentWait)
        return state.withLock {
            while !isTrue(), !isCancelled, state.wait(until: deadline) {}
            return isTrue() && !isCancelled
        }
    }

    private func file(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }
}
