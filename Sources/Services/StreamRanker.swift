import UIKit
import VideoToolbox

/// What this Apple TV can decode and display.
public struct DeviceCapabilities: Equatable, Sendable {
    public let maxQuality: StreamQuality
    public let decodesHEVC: Bool

    public init(maxQuality: StreamQuality, decodesHEVC: Bool) {
        self.maxQuality = maxQuality
        self.decodesHEVC = decodesHEVC
    }

    public static let all = DeviceCapabilities(maxQuality: .uhd, decodesHEVC: true)

    /// Apple TV HD: 1080p output and no HEVC hardware decoder (its A8 cannot decode HEVC in software in real time).
    @MainActor public static var current: DeviceCapabilities {
        DeviceCapabilities(
            maxQuality: UIScreen.main.nativeBounds.height >= 2160 ? .uhd : .fullHD,
            decodesHEVC: VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)
        )
    }
}

/// Orders extension streams so the best one for this device comes first.
public enum StreamRanker {
    /// Removes duplicates (same source returned by several extensions) and sorts:
    /// playable > video codec the device decodes > not a cam or 3D release > instant (cached) source > highest quality the display supports > higher quality above the cap.
    public static func rank(_ streams: [StreamItem], device: DeviceCapabilities = .all) -> [StreamItem] {
        rankWithReleases(streams, device: device).map(\.stream)
    }

    /// `rank`, keeping each stream's parsed release so callers do not parse it again.
    public static func rankWithReleases(
        _ streams: [StreamItem], device: DeviceCapabilities = .all
    ) -> [(stream: StreamItem, release: ReleaseInfo)] {
        var seen = Set<String>()
        // Parsed once per stream: sorting calls the comparator n·log n times.
        let entries = streams.filter { seen.insert($0.id).inserted }.enumerated().map { offset, stream in
            let release = stream.release
            return (offset: offset, stream: stream, release: release, key: sortKey(stream, release, device: device))
        }
        // Stable sort: extension order breaks ties.
        return entries.sorted { lhs, rhs in
            if lhs.key != rhs.key { return lhs.key.lexicographicallyPrecedes(rhs.key) }
            return lhs.offset < rhs.offset
        }.map { (stream: $0.stream, release: $0.release) }
    }

    /// Streams to try, in order, when the user presses "Lecture". HEVC is left out on a device that cannot decode
    /// it (Apple TV HD): it was tried last and always ended in a failure. The source picker still lists it.
    public static func playbackCandidates(_ streams: [StreamItem], device: DeviceCapabilities = .all, limit: Int = 3) -> [StreamItem] {
        Array(rankWithReleases(streams, device: device)
            .filter { $0.stream.isPlayable && (device.decodesHEVC || $0.release.videoCodec != .hevc) }
            .map(\.stream)
            .prefix(limit))
    }

    /// Puts first the best candidate from the same release group as the episode just watched (Stremio's
    /// `bingeGroup`), so a series keeps its dub, subtitles and quality from one episode to the next.
    public static func continuing(_ candidates: [StreamItem], from streams: [StreamItem], bingeGroup: String?) -> [StreamItem] {
        guard let bingeGroup,
              let same = rank(streams).first(where: { $0.isPlayable && $0.behaviorHints?.bingeGroup == bingeGroup }) else {
            return candidates
        }
        return [same] + candidates.filter { $0.id != same.id }
    }

    /// Lower is better for every component.
    private static func sortKey(_ stream: StreamItem, _ release: ReleaseInfo, device: DeviceCapabilities) -> [Int] {
        let quality = release.resolution ?? .sd
        let fitsDisplay = quality <= device.maxQuality
        let decodable = device.decodesHEVC || release.videoCodec != .hevc
        return [
            stream.isPlayable ? 0 : 1,
            decodable ? 0 : 1,
            // A cinema recording or a side-by-side 3D picture is never what someone wants on a TV.
            release.origin == .cam || release.is3D ? 1 : 0,
            stream.isInstant ? 0 : 1,
            fitsDisplay ? 0 : 1,
            fitsDisplay ? -quality.rawValue : quality.rawValue,
        ]
    }
}
