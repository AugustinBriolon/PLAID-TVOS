import Foundation

/// What the phone keeps of a film it converts for AirPlay video: the segments from a little behind what the TV last
/// asked for to a little ahead of it, so a film of tens of gigabytes never fills the phone.
public struct HLSWindow: Sendable {
    public struct Limits: Sendable {
        /// Segments converted ahead of the TV before the conversion waits (about 2 minutes).
        public var ahead = 30
        /// Segments kept behind the TV for a short jump back (about 1 minute).
        public var behind = 15

        public init() {}

        /// Whether a jump to `target` stays inside what is kept around `playhead` (both in seconds), with a segment
        /// of margin on each side; outside, the film is converted again from the target.
        public func keeps(_ target: Double, playingAt playhead: Double, segmentDuration: Double = 4) -> Bool {
            let back = Double(behind - 1) * segmentDuration
            let forward = Double(ahead - 1) * segmentDuration
            return target >= playhead - back && target <= playhead + forward
        }
    }

    private let limits: Limits
    private var segments: [(index: Int, duration: Double)] = []
    private var isComplete = false
    private var newestRequested = 0
    private var firstKept = 0

    public init(limits: Limits = Limits()) {
        self.limits = limits
    }

    public mutating func add(index: Int, duration: Double) {
        segments.append((index, duration))
    }

    /// The conversion reached the end of the film.
    public mutating func finish() {
        isComplete = true
    }

    /// The TV asked for a segment: returns the ones now too far behind to keep.
    public mutating func requested(_ index: Int) -> [Int] {
        newestRequested = max(newestRequested, index)
        let keepFrom = newestRequested - limits.behind
        guard keepFrom > firstKept else { return [] }
        defer { firstKept = keepFrom }
        return Array(firstKept..<keepFrom)
    }

    /// False while enough is ready ahead of the TV: the conversion waits.
    public var hasRoomAhead: Bool {
        (segments.last?.index ?? -1) - newestRequested < limits.ahead
    }

    /// Every segment made so far stays listed, as HLS asks of a growing playlist; the old ones are gone from disk.
    public var playlist: String {
        HLSPlaylist.text(segments: segments, targetDuration: 4, kind: .growing(isComplete: isComplete))
    }
}
