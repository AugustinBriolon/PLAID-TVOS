import Foundation

/// The whole film cut into HLS segments before any of it is converted: each starts on a keyframe the file lists and
/// lasts at least `targetDuration`, so the playlist's durations are exact and the TV shows the film's real timeline.
public struct HLSPlan: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        /// In seconds from the start of the film.
        public let start: Double
        public let duration: Double
    }

    public let segments: [Segment]

    /// Nil when the file lists too few keyframes to cut on.
    public init?(keyframes: [Double], duration: Double, targetDuration: Double = 6) {
        let keyframes = Set(keyframes.filter { $0 >= 0 && $0 < duration }).sorted()
        guard keyframes.count > 1 else { return nil }
        var starts = [keyframes[0]]
        for keyframe in keyframes.dropFirst() where keyframe - (starts.last ?? 0) >= targetDuration - 0.001 { starts.append(keyframe) }
        segments = starts.indices.map { index in
            Segment(start: starts[index], duration: (index + 1 < starts.count ? starts[index + 1] : duration) - starts[index])
        }
    }

    /// The segment that holds `seconds`.
    public func index(at seconds: Double) -> Int {
        max((segments.firstIndex { $0.start > seconds } ?? segments.count) - 1, 0)
    }

    public var playlist: String {
        HLSPlaylist.text(segments: segments.enumerated().map { ($0.offset, $0.element.duration) }, targetDuration: 0, kind: .wholeFilm)
    }
}
