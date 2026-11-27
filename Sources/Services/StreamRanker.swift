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
    /// playable > video codec the device decodes > instant (cached) source > highest quality the display supports > higher quality above the cap.
    public static func rank(_ streams: [StreamItem], device: DeviceCapabilities = .all) -> [StreamItem] {
        var seen = Set<String>()
        let unique = streams.filter { seen.insert($0.id).inserted }
        // Stable sort: extension order breaks ties.
        return unique.enumerated().sorted { lhs, rhs in
            let left = sortKey(lhs.element, device: device)
            let right = sortKey(rhs.element, device: device)
            if left != right { return left.lexicographicallyPrecedes(right) }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// Streams to try, in order, when the user presses "Lecture". HEVC is left out on a device that cannot decode
    /// it (Apple TV HD): it was tried last and always ended in a failure. The source picker still lists it.
    public static func playbackCandidates(_ streams: [StreamItem], device: DeviceCapabilities = .all, limit: Int = 3) -> [StreamItem] {
        Array(rank(streams, device: device).filter { $0.isPlayable && (device.decodesHEVC || !$0.isHEVC) }.prefix(limit))
    }

    /// Lower is better for every component.
    private static func sortKey(_ stream: StreamItem, device: DeviceCapabilities) -> [Int] {
        let quality = stream.quality
        let fitsDisplay = quality <= device.maxQuality
        let decodable = device.decodesHEVC || !stream.isHEVC
        return [
            stream.isPlayable ? 0 : 1,
            decodable ? 0 : 1,
            stream.isInstant ? 0 : 1,
            fitsDisplay ? 0 : 1,
            fitsDisplay ? -quality.rawValue : quality.rawValue,
        ]
    }
}
