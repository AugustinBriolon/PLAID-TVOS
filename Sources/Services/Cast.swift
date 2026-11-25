import Foundation

/// « Lire sur… » (ADR 0060): what a phone hands to another Plaid screen of the account. The receiving screen opens
/// the same source at the same second, with the same audio and subtitles.
public struct CastRequest: Codable, Equatable, Sendable {
    public var item: MediaItem
    public var video: VideoItem?
    public var stream: StreamItem
    public var position: Double
    public var audioTitle: String?
    public var subtitleTitle: String?
    public var subtitlesOff: Bool?

    public init(item: MediaItem, video: VideoItem?, stream: StreamItem, position: Double,
                audioTitle: String? = nil, subtitleTitle: String? = nil, subtitlesOff: Bool? = nil) {
        self.item = item
        self.video = video
        self.stream = stream
        self.position = position
        self.audioTitle = audioTitle
        self.subtitleTitle = subtitleTitle
        self.subtitlesOff = subtitlesOff
    }

    /// A few seconds back: the hand-over takes a moment and the viewer should not miss a line.
    public var startPosition: Double { max(0, position - 5) }
}

/// A screen that can receive a « Lire sur… »: an Apple TV running Plaid on the same account.
public struct CastTarget: Identifiable, Equatable, Sendable {
    public let id: String
    /// Apple only gives apps « Apple TV », not the name the owner chose: renamed on the account page, it shows here.
    public let name: String
    /// « Apple TV 4K (3e génération) »: tells two unnamed Apple TVs apart.
    public let model: String?
    /// Plaid was open on it a few minutes ago: the request will most likely be picked up at once.
    public let isAwake: Bool

    /// Apple TVs of the account other than this device; the Worker counts a screen as seen at most every 5 minutes.
    public static func targets(from devices: [DeviceSession], now: Date = Date()) -> [CastTarget] {
        devices.filter { device in
            guard !device.isCurrent, !device.isBrowser else { return false }
            let label = "\(device.model ?? "") \(device.name)".lowercased()
            return label.contains("apple tv") || label.contains("appletv")
        }.map { device in
            let seen = device.lastSeenAtMs.map { Date(timeIntervalSince1970: $0 / 1000) } ?? .distantPast
            return CastTarget(id: device.id, name: device.name, model: device.model == device.name ? nil : device.model,
                              isAwake: now.timeIntervalSince(seen) < 6 * 60)
        }.sorted { ($0.isAwake ? 0 : 1, $0.name) < ($1.isAwake ? 0 : 1, $1.name) }
    }
}
