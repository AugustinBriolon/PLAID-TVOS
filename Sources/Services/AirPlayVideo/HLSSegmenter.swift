import Foundation

/// Groups the one-frame fragments libVLC writes into HLS segments an AirPlay receiver can start from: each begins
/// on a keyframe and lasts at least `targetDuration` seconds.
public struct HLSSegmenter {
    public struct Segment: Equatable, Sendable {
        public let index: Int
        public let data: Data
        public let duration: Double
    }

    private let targetDuration: Double
    /// Where each next segment starts, when the film was planned ahead (`HLSPlan`): cuts fall there, nowhere else.
    private var plannedStarts: [Double]?
    private var data = Data()
    private var index = 0
    private var start: Double?
    private var latest: Double?
    private var frameDuration = 0.0
    private var hasStarted = false

    public init(targetDuration: Double = 4) {
        self.targetDuration = targetDuration
    }

    /// Cuts the conversion that starts at segment `first` of `plan` exactly as the plan says.
    public init(plan: HLSPlan, from first: Int) {
        targetDuration = 0
        index = first
        plannedStarts = plan.segments.dropFirst(first + 1).map(\.start)
    }

    /// The file's clock and libVLC's differ by a few milliseconds; keyframes are never this close.
    private static let plannedCutSlack = 0.1

    private mutating func startsNewSegment(at time: Double, since start: Double) -> Bool {
        guard plannedStarts != nil else { return time - start >= targetDuration - 0.001 }
        guard let next = plannedStarts?.first, time >= next - Self.plannedCutSlack else { return false }
        plannedStarts?.removeFirst()
        return true
    }

    /// Adds the next fragment and returns the segment it closes, if it opens a new one.
    public mutating func add(_ fragment: FragmentedMP4Reader.Fragment) -> Segment? {
        // A conversion that starts mid-film may open on sound or on a frame no decoder can start from: the stream
        // begins at its first keyframe, as the playlist promises (a TV showed no picture until the next one).
        guard hasStarted || (fragment.videoTime != nil && fragment.startsWithKeyframe) else { return nil }
        hasStarted = true
        var closed: Segment?
        if let time = fragment.videoTime {
            // A millisecond of slack: timestamps are rounded, and a keyframe at 3.9999 s must not wait for the next.
            if fragment.startsWithKeyframe, let start, startsNewSegment(at: time, since: start) { closed = close(at: time) }
            if start == nil { start = time }
            if let latest { frameDuration = time - latest }
            latest = time
        }
        data.append(fragment.data)
        return closed
    }

    /// The last segment, once the stream has ended.
    public mutating func finish() -> Segment? {
        guard let latest, !data.isEmpty else { return nil }
        return close(at: latest + frameDuration)
    }

    private mutating func close(at end: Double) -> Segment {
        let segment = Segment(index: index, data: data, duration: end - (start ?? end))
        data = Data()
        index += 1
        start = nil
        return segment
    }
}

/// The playlist an Apple player reads: the header, then the segments made so far, oldest first.
public enum HLSPlaylist {
    public static let headerName = "init.mp4"

    public static func segmentName(_ index: Int) -> String { "segment\(index).m4s" }

    public enum Kind: Equatable, Sendable {
        /// Segments are added as the film is converted; `isComplete` once it has ended.
        case growing(isComplete: Bool)
        /// Every segment of the film is listed from the start.
        case wholeFilm
    }

    /// `start`: where a whole-film player begins (EXT-X-START): a Samsung TV ignores the position the phone asks.
    public static func text(segments: [(index: Int, duration: Double)], targetDuration: Double, kind: Kind, start: Double? = nil) -> String {
        let longest = segments.map(\.duration).max() ?? 0
        var lines = [
            "#EXTM3U",
            "#EXT-X-VERSION:7",
            "#EXT-X-TARGETDURATION:\(Int(max(longest, targetDuration).rounded(.up)))",
            "#EXT-X-MEDIA-SEQUENCE:\(segments.first?.index ?? 0)",
            "#EXT-X-INDEPENDENT-SEGMENTS",
            "#EXT-X-MAP:URI=\"\(headerName)\"",
        ]
        // A playlist that grows from its first segment: without the start tag a player begins near its end, as if live.
        lines.insert(contentsOf: kind == .wholeFilm ? ["#EXT-X-PLAYLIST-TYPE:VOD"] : ["#EXT-X-PLAYLIST-TYPE:EVENT", "#EXT-X-START:TIME-OFFSET=0"], at: 4)
        if kind == .wholeFilm, let start, start > 0 { lines.insert(String(format: "#EXT-X-START:TIME-OFFSET=%.3f,PRECISE=YES", start), at: 5) }
        for segment in segments {
            lines.append("#EXTINF:\(String(format: "%.5f", segment.duration)),")
            lines.append(segmentName(segment.index))
        }
        if kind != .growing(isComplete: false) { lines.append("#EXT-X-ENDLIST") }
        return lines.joined(separator: "\n") + "\n"
    }
}
