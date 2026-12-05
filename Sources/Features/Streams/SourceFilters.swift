import Foundation

/// The sound a source carries, as its name says: what « Son » filters on.
enum SourceSound: CaseIterable, Hashable, Sendable {
    case atmos, surround, stereo

    var label: String {
        switch self {
        case .atmos: "Atmos"
        case .surround: "5.1 et plus"
        case .stereo: "Stéréo"
        }
    }

    /// A source whose name says nothing about its sound matches none: it is not what was asked for.
    func includes(_ release: ReleaseInfo) -> Bool {
        switch self {
        case .atmos: release.hasAtmos
        case .surround: release.hasAtmos || ["5.1", "7.1"].contains(release.channels ?? "")
            || [.trueHD, .dtsX, .dtsHDMA].contains(release.audioCodec)
        case .stereo: ["2.0", "1.0"].contains(release.channels ?? "")
        }
    }
}

/// The iPhone's technical filters over the source list (ADR 0060): quality, sound, French, and the screen the film
/// will play on, which hides what that screen cannot show.
struct SourceFilters: Equatable {
    var quality: StreamQuality?
    var sound: SourceSound?
    var frenchOnly = false
    /// A TV the film will be sent to; nil for this device.
    var target: CastDeviceMemory.Device?
    /// The sources the target cannot show, listed anyway.
    var showsIncompatible = false

    func matches(_ row: SourcePresentation) -> Bool {
        (quality.map { row.release.resolution == $0 } ?? true)
            && (sound?.includes(row.release) ?? true)
            && (!frenchOnly || row.release.audioLanguages.contains("fr"))
    }

    /// What the target makes of a source; nil when it plays here.
    func verdict(for row: SourcePresentation) -> CastVerdict? {
        target?.profile.verdict(CastMedia(release: row.release))
    }

    /// The rows to list, and how many the target hides.
    func apply(to rows: [SourcePresentation]) -> (shown: [SourcePresentation], hidden: Int) {
        let matching = rows.filter(matches)
        guard !showsIncompatible else { return (matching, 0) }
        let shown = matching.filter { verdict(for: $0) != .cannot }
        return (shown, matching.count - shown.count)
    }
}
