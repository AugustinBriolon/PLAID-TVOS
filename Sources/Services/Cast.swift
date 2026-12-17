import Foundation

/// « Lire sur… » (ADR 0060): what a phone hands to another Plaid screen of the account. The receiving screen opens
/// the same source at the same second, with the same audio and subtitles.
public struct CastRequest: Codable, Equatable, Sendable {
    /// Set by the server when it hands the request over: the screen reports the outcome under it (ADR 0084).
    public var id: String?
    public var item: MediaItem
    public var video: VideoItem?
    public var stream: StreamItem
    public var position: Double
    public var audioTitle: String?
    public var subtitleTitle: String?
    public var subtitlesOff: Bool?

    public init(item: MediaItem, video: VideoItem?, stream: StreamItem, position: Double,
                audioTitle: String? = nil, subtitleTitle: String? = nil, subtitlesOff: Bool? = nil, id: String? = nil) {
        self.id = id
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
    /// The model even when the screen is named after it, to recognise it on the Wi-Fi.
    let hardware: String
    private let askedAtMs: Double

    /// Screens of the account, other than this one, whose Plaid has asked for « Lire sur… » requests at least once:
    /// only builds that can receive ask. The Worker records the ask at most once a minute, the TV asks every 10 s
    /// (ADR 0063): « open » is an ask seen in the last 90 s.
    public static func targets(from devices: [DeviceSession], now: Date = Date()) -> [CastTarget] {
        devices.compactMap { device in
            guard !device.isCurrent, let seenMs = device.castSeenAtMs else { return nil }
            return CastTarget(id: device.id, name: device.name, model: device.model == device.name ? nil : device.model,
                              isOpen: now.timeIntervalSince1970 - seenMs / 1000 < 90, hardware: device.model ?? device.name,
                              askedAtMs: seenMs)
        }.sorted { ($0.isOpen ? 0 : 1, $0.name) < ($1.isOpen ? 0 : 1, $1.name) }
    }

    /// The screens that can be the Apple TVs on this Wi-Fi: for each model, as many as were found there, the ones
    /// that asked last. An account also keeps the Apple TVs of another home and earlier installs of the same one.
    public static func inReach(_ targets: [CastTarget], nearbyModels: [String]) -> [CastTarget] {
        let kept = Dictionary(grouping: targets, by: \.hardware).flatMap { model, screens in
            screens.sorted { $0.askedAtMs > $1.askedAtMs }.prefix(nearbyModels.count { $0 == model })
        }.map(\.id)
        return targets.filter { kept.contains($0.id) }
    }
}

/// What the server says about a handed-over request: `status` (`waiting`, `playing` = picked up, `expired`,
/// `unknown`) and, from ADR 0084, whether the screen really started (`outcome` `started` or `failed`).
public struct CastStatus: Equatable, Sendable {
    public var status: String
    public var outcome: String?
    public var message: String?

    public init(status: String, outcome: String? = nil, message: String? = nil) {
        self.status = status
        self.outcome = outcome
        self.message = message
    }
}

/// What the phone does next while it follows a request it handed to a screen (ADR 0084).
public enum CastFollowUp: Equatable, Sendable {
    case keepWaiting
    /// The screen plays it: the phone closes its player.
    case handedOver
    /// The screen took it but could not play: the phone keeps playing and says why.
    case failed(String)
    /// Nobody took it in time.
    case noAnswer

    /// A request waits this long on the server for its screen (`CAST_LIFETIME_MS`).
    public static let pickUpWait: TimeInterval = 120
    /// Opening a source can take a while (extensions, debrid). A screen built before ADR 0084 never answers: past
    /// this, the phone closes as it always did.
    public static let outcomeWait: TimeInterval = 45

    public static func next(_ status: CastStatus, waited: TimeInterval, sincePickUp: TimeInterval?) -> CastFollowUp {
        if status.status == "expired" { return .noAnswer }
        guard status.status == "playing", let sincePickUp else { return waited >= pickUpWait ? .noAnswer : .keepWaiting }
        switch status.outcome {
        case "started": return .handedOver
        case "failed": return .failed(status.message ?? "Lecture impossible.")
        default: return sincePickUp >= outcomeWait ? .handedOver : .keepWaiting
        }
    }
}
