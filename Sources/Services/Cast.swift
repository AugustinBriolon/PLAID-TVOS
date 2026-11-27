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
    /// Plaid is open on it right now: a request starts playing within seconds. Otherwise it waits for Plaid to open.
    public let isOpen: Bool

    /// Screens of the account, other than this one, whose Plaid has asked for « Lire sur… » requests at least once:
    /// only builds that can receive ask. The Worker records the ask at most once a minute, the TV asks every 10 s
    /// (ADR 0063): « open » is an ask seen in the last 90 s.
    public static func targets(from devices: [DeviceSession], now: Date = Date()) -> [CastTarget] {
        devices.compactMap { device in
            guard !device.isCurrent, let seenMs = device.castSeenAtMs else { return nil }
            return CastTarget(id: device.id, name: device.name, model: device.model == device.name ? nil : device.model,
                              isOpen: now.timeIntervalSince1970 - seenMs / 1000 < 90)
        }.sorted { ($0.isOpen ? 0 : 1, $0.name) < ($1.isOpen ? 0 : 1, $1.name) }
    }
}
