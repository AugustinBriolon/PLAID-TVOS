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
    /// playable > video codec the device decodes > not a cam or 3D release > audio in `audioLanguage` > instant
    /// (cached) source > highest quality the display supports > higher quality above the cap.
    /// `audioLanguage`: ISO 639-1 code of the profile's preferred audio; nil leaves languages out of the order.
    public static func rank(_ streams: [StreamItem], device: DeviceCapabilities = .all, audioLanguage: String? = nil) -> [StreamItem] {
        rankWithReleases(streams, device: device, audioLanguage: audioLanguage).map(\.stream)
    }

    /// `rank`, keeping each stream's parsed release so callers do not parse it again.
    public static func rankWithReleases(
        _ streams: [StreamItem], device: DeviceCapabilities = .all, audioLanguage: String? = nil
    ) -> [(stream: StreamItem, release: ReleaseInfo)] {
        var seen = Set<String>()
        // Parsed once per stream: sorting calls the comparator n·log n times.
        let entries = streams.filter { seen.insert($0.id).inserted }.enumerated().map { offset, stream in
            let release = stream.release
            return (offset: offset, stream: stream, release: release, key: sortKey(stream, release, device: device, audioLanguage: audioLanguage))
        }
        // Stable sort: extension order breaks ties.
        return entries.sorted { lhs, rhs in
            if lhs.key != rhs.key { return lhs.key.lexicographicallyPrecedes(rhs.key) }
            return lhs.offset < rhs.offset
        }.map { (stream: $0.stream, release: $0.release) }
    }

    /// Streams to try, in order, when the user presses "Lecture". HEVC is left out on a device that cannot decode
    /// it (Apple TV HD): it was tried last and always ended in a failure. The source picker still lists it.
    public static func playbackCandidates(_ streams: [StreamItem], device: DeviceCapabilities = .all,
                                          audioLanguage: String? = nil, limit: Int = 3) -> [StreamItem] {
        Array(rankWithReleases(streams, device: device, audioLanguage: audioLanguage)
            .filter { $0.stream.isPlayable && (device.decodesHEVC || $0.release.videoCodec != .hevc) }
            .map(\.stream)
            .prefix(limit))
    }

    /// Puts first the best candidate from the same release group as the episode just watched (Stremio's
    /// `bingeGroup`), so a series keeps its dub, subtitles and quality from one episode to the next.
    public static func continuing(_ candidates: [StreamItem], from streams: [StreamItem], bingeGroup: String?,
                                  audioLanguage: String? = nil) -> [StreamItem] {
        guard let bingeGroup,
              let same = rank(streams, audioLanguage: audioLanguage).first(where: { $0.isPlayable && $0.behaviorHints?.bingeGroup == bingeGroup }) else {
            return candidates
        }
        return [same] + candidates.filter { $0.id != same.id }
    }

    /// How well a release's audio fits `language`: 0 names it, 1 says nothing (often the original version, maybe a
    /// multi-audio file), 2 names only other languages. Lower is better.
    static func audioMatch(_ release: ReleaseInfo, language: String?) -> Int {
        guard let language else { return 0 }
        if release.audioLanguages.contains(language) || (language == "fr" && release.frenchVariant != nil) { return 0 }
        return release.audioLanguages.isEmpty ? 1 : 2
    }

    /// Lower is better for every component.
    private static func sortKey(_ stream: StreamItem, _ release: ReleaseInfo, device: DeviceCapabilities,
                                audioLanguage: String?) -> [Int] {
        let quality = release.resolution ?? .sd
        let fitsDisplay = quality <= device.maxQuality
        let decodable = device.decodesHEVC || release.videoCodec != .hevc
        return [
            stream.isPlayable ? 0 : 1,
            decodable ? 0 : 1,
            // A cinema recording or a side-by-side 3D picture is never what someone wants on a TV.
            release.origin == .cam || release.is3D ? 1 : 0,
            // Before speed and quality: a 4K file in a language the viewer does not speak is not the best source.
            audioMatch(release, language: audioLanguage),
            stream.isInstant ? 0 : 1,
            fitsDisplay ? 0 : 1,
            fitsDisplay ? -quality.rawValue : quality.rawValue,
        ]
    }
}
