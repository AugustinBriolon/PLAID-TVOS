import Foundation

/// What can go to a TV as it is, and what cannot (ADR 0060). Codecs are libVLC's four-character codes
/// (`CastDiagnostics.fourCC`): `h264`, `hevc`, `a52 `, `trhd`.
public enum CastCompatibility {
    public struct AudioTrack: Equatable, Sendable {
        public var id: Int32
        public var codec: String
        public var language: String?

        public init(id: Int32, codec: String, language: String? = nil) {
            (self.id, self.codec, self.language) = (id, codec, language)
        }
    }

    /// Sound the phone cannot convert for a TV: the iPhone's libVLC has no TrueHD decoder (« cannot find audio
    /// decoder », measured with a TrueHD film), so the stream went out without sound.
    static let unconvertibleAudio: Set<String> = ["trhd", "mlp"]

    public static func canConvert(audio codec: String) -> Bool {
        !unconvertibleAudio.contains(codec.trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// The sound track to send: the one chosen in the player, unless the phone cannot convert it; then another of
    /// the same language, else the first one it can. Nil keeps the film's default (nothing better is there).
    public static func audioTrack(chosen: Int32?, among tracks: [AudioTrack]) -> Int32? {
        let current = tracks.first { $0.id == chosen } ?? tracks.first
        guard let current, !canConvert(audio: current.codec) else { return chosen }
        let convertible = tracks.filter { canConvert(audio: $0.codec) }
        return (convertible.first { $0.language == current.language && current.language != nil } ?? convertible.first)?.id ?? chosen
    }

    /// libVLC's own Chromecast output passes H.264 and VP8 pictures on as they are. Anything else it converts to a
    /// codec it has no encoder for on iOS (« cannot encode one frame »): the TV then plays the sound alone.
    public static func libVLCCastKeepsPicture(videoCodec: String) -> Bool {
        ["h264", "avc1", "vp80"].contains(videoCodec.trimmingCharacters(in: .whitespaces).lowercased())
    }

    /// What the viewer reads when a TV cannot show the film: which device, and what to pick instead.
    public static func pictureRefusedNotice(device: String, format: String) -> String {
        "« \(device) » ne peut pas afficher cette vidéo (\(format)). Choisissez une source compatible, ou regardez ici."
    }

    /// libVLC's media options with this sound track chosen when the film opens, in place of an earlier choice: a
    /// sound change during libVLC's cast opens the film again rather than switching the track under the stream.
    public static func libVLCOptions(_ options: [String], audioTrack id: Int32) -> [String] {
        options.filter { !$0.hasPrefix(":audio-track-id=") } + [":audio-track-id=\(id)"]
    }

    /// What the track panel says in place of the subtitle list during libVLC's cast, the one a TV gets when it
    /// refuses the whole-film stream: it carries no subtitle track.
    public static let subtitlesNotCastNotice = "Cette TV ne reçoit pas les sous-titres : elle lit le film en mode compatible."
}

// MARK: - What a TV can show, before the film is sent (ADR 0060)

/// A picture's codec as the cast rules know it: what Google's table lists per device.
public enum CastVideoCodec: String, Codable, Hashable, Sendable {
    case h264, hevc, vp9, av1, other

    /// From libVLC's four-character code (`h264`, `hevc`, `av01`).
    public init(fourCC: String) {
        switch fourCC.trimmingCharacters(in: .whitespaces).lowercased() {
        case "h264", "avc1", "avc3": self = .h264
        case "hevc", "hvc1", "hev1": self = .hevc
        case "vp90", "vp09": self = .vp9
        case "av01": self = .av1
        default: self = .other
        }
    }

    /// From what a source's name says; nil when it says nothing.
    public init?(release codec: ReleaseInfo.VideoCodec?) {
        switch codec {
        case .h264: self = .h264
        case .hevc: self = .hevc
        case .av1: self = .av1
        case .vc1, .mpeg2, .xvid: self = .other
        case nil: return nil
        }
    }

    var label: String {
        switch self {
        case .h264: "H.264"
        case .hevc: "HEVC"
        case .vp9: "VP9"
        case .av1: "AV1"
        case .other: "ce format"
        }
    }
}

/// The picture to send: codec and height, either known (libVLC read the film) or read from the source's name.
public struct CastMedia: Equatable, Sendable {
    public var codec: CastVideoCodec?
    public var height: Int?
    /// False when no sound track can be converted (TrueHD only): the TV would get the picture alone.
    public var hasConvertibleSound = true

    public init(codec: CastVideoCodec?, height: Int?, hasConvertibleSound: Bool = true) {
        (self.codec, self.height, self.hasConvertibleSound) = (codec, height, hasConvertibleSound)
    }

    public init(release: ReleaseInfo) {
        let height: Int? = switch release.resolution {
        case .uhd: 2160
        case .fullHD: 1080
        case .hd720: 720
        case .sd: 480
        case nil: nil
        }
        self.init(codec: CastVideoCodec(release: release.videoCodec), height: height,
                  hasConvertibleSound: release.audioCodec.map { $0 != .trueHD } ?? true)
    }

    /// « 4K HEVC », « 1080p H.264 », « HEVC », « 4K ».
    public var label: String {
        let size = height.map { $0 >= 2000 ? "4K" : "\($0)p" }
        return [size, codec.map(\.label)].compactMap { $0 }.joined(separator: " ")
    }
}

/// What a device decodes: its codecs, up to a picture height.
public struct CastCapability: Codable, Equatable, Sendable {
    public var codecs: Set<CastVideoCodec>
    public var maxHeight: Int

    public init(codecs: Set<CastVideoCodec>, maxHeight: Int) {
        (self.codecs, self.maxHeight) = (codecs, maxHeight)
    }

    /// What it does not know stays possible: a source whose name gives no codec is not refused for it.
    public func plays(_ media: CastMedia) -> Bool {
        (media.codec.map(codecs.contains) ?? true) && (media.height.map { $0 <= maxHeight } ?? true)
    }
}

public enum CastVerdict: Equatable, Sendable {
    case plays, mayPlay, cannot
}

/// What a Chromecast surely plays, and the most it may play. Both are the same once the model tells it all; they
/// differ for a model name several devices share (« Chromecast » is both a 3rd generation, 1080p without HEVC, and
/// a Chromecast with Google TV, 4K HEVC) until a cast to that device shows which one it is (`learn`).
public struct CastDeviceProfile: Codable, Equatable, Sendable {
    public var sure: CastCapability
    public var best: CastCapability
    /// The device decodes 5.1 AAC; else the phone sends the sound as stereo AAC. A Chromecast up to the 3rd
    /// generation and the Ultra decode stereo AAC only (Plex and Jellyfin cap AAC at 2 channels for them): a tester's
    /// Chromecast stopped on an error half a second after it started playing a 5.1 stream (2026-12-07).
    public var surroundSound: Bool

    public init(sure: CastCapability, best: CastCapability, surroundSound: Bool = true) {
        (self.sure, self.best, self.surroundSound) = (sure, best, surroundSound)
    }

    private enum CodingKeys: String, CodingKey { case sure, best, surroundSound }

    /// Profiles kept before `surroundSound` existed read as stereo: the safe sound for any device.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sure = try container.decode(CastCapability.self, forKey: .sure)
        best = try container.decode(CastCapability.self, forKey: .best)
        surroundSound = try container.decodeIfPresent(Bool.self, forKey: .surroundSound) ?? false
    }

    private static let fullHD = CastCapability(codecs: [.h264], maxHeight: 1080)
    private static let uhd = CastCapability(codecs: [.h264, .hevc, .vp9], maxHeight: 2160)

    /// An AirPlay screen publishes no codecs: H.264 up to 1080p plays on any of them (Apple TV HD included); HEVC and
    /// 4K depend on the device (an Apple TV 4K or a recent TV), learned by its first AirPlay video.
    public static let airPlay = CastDeviceProfile(sure: fullHD, best: CastCapability(codecs: [.h264, .hevc], maxHeight: 2160))

    /// From the model a device announces (`md`), after Google's « Supported Media for Google Cast » table. A TV
    /// with Cast built in announces its own model number: assumed to be like a Google TV, until a cast says.
    public static func forModel(_ model: String?) -> CastDeviceProfile {
        switch model?.trimmingCharacters(in: .whitespaces).lowercased() {
        case "chromecast ultra":
            return .init(sure: uhd, best: uhd, surroundSound: false)
        case "google tv streamer":
            var streamer = uhd
            streamer.codecs.insert(.av1)
            return .init(sure: streamer, best: streamer)
        case "chromecast hd":
            let hd = CastCapability(codecs: [.h264, .hevc, .vp9], maxHeight: 1080)
            return .init(sure: hd, best: hd)
        case "google nest hub", "google nest hub max":
            let hub = CastCapability(codecs: [.h264, .vp9], maxHeight: 720)
            return .init(sure: hub, best: hub, surroundSound: false)
        case "chromecast":
            // A 3rd generation (stereo AAC only) or a Chromecast with Google TV: stereo until the device says which.
            return .init(sure: fullHD, best: uhd, surroundSound: false)
        default:
            return .init(sure: fullHD, best: uhd)
        }
    }

    /// What the receiver's own user agent tells, for the one model name two devices share (« Chromecast »): the
    /// Cast OS of a 1st to 3rd generation (`X11; Linux armv7l … CrKey`, the tester's, 2026-12-07) plays 1080p H.264
    /// with stereo sound; a Chromecast with Google TV runs Android. Other models already say what they are.
    public mutating func learn(userAgent: String, model: String?) {
        guard model?.trimmingCharacters(in: .whitespaces).lowercased() == "chromecast" else { return }
        // Widening only from the model's guess: what later casts taught (a refused format, stereo after an error) stays.
        if userAgent.contains("Android"), self == .forModel(model) {
            sure = Self.uhd
            best = Self.uhd
            surroundSound = true
        } else if userAgent.contains("CrKey"), userAgent.contains("X11") {
            sure = Self.fullHD
            best = Self.fullHD
            surroundSound = false
        }
    }

    public func verdict(_ media: CastMedia) -> CastVerdict {
        if sure.plays(media) { return .plays }
        return best.plays(media) ? .mayPlay : .cannot
    }

    /// The device played it: it can, for sure.
    public mutating func learn(played media: CastMedia) {
        if let codec = media.codec { sure.codecs.insert(codec) }
        if let height = media.height { sure.maxHeight = max(sure.maxHeight, height) }
        best.codecs.formUnion(sure.codecs)
        best.maxHeight = max(best.maxHeight, sure.maxHeight)
    }

    /// The device refused it: a codec it was not known to play is the reason, else the size.
    public mutating func learn(refused media: CastMedia) {
        if let codec = media.codec, !sure.codecs.contains(codec) {
            best.codecs.remove(codec)
        } else if let height = media.height, height > sure.maxHeight {
            best.maxHeight = sure.maxHeight
        }
    }

    /// One short line under the device in « Lire sur » for this film, and whether it reads as a problem.
    public func note(for media: CastMedia) -> (text: String, verdict: CastVerdict) {
        let verdict = verdict(media)
        let format = media.label.isEmpty ? "ce film" : media.label
        var text = switch verdict {
        case .plays: "\(format) · compatible"
        case .mayPlay: "\(format) selon le modèle"
        case .cannot: "Ne lit pas \(format)\(best.maxHeight < 2160 ? " · max \(best.maxHeight)p" : "")"
        }
        if verdict != .cannot, !media.hasConvertibleSound { text += " · sans son (TrueHD)" }
        return (text, verdict)
    }

    /// What it surely plays, in words: « jusqu'au 1080p, en H.264 ». The most it may play is a guess: never said.
    public var limits: String {
        let size = sure.maxHeight >= 2160 ? "4K" : "\(sure.maxHeight)p"
        let order: [CastVideoCodec] = [.h264, .hevc, .vp9, .av1]
        return "jusqu'au \(size), en \(order.filter(sure.codecs.contains).map(\.label).joined(separator: " ou "))"
    }

    /// Whether to ask before sending: always for a source the device cannot show, and for one it may not show when
    /// another source of the film surely plays (the viewer then picks; nothing is ever blocked).
    public static func asks(_ verdict: CastVerdict, hasAlternative: Bool) -> Bool {
        verdict == .cannot || (verdict == .mayPlay && hasAlternative)
    }

    /// The best-ranked source this device surely plays, other than the one playing; nil when none does.
    public func compatibleSource(in ranked: [(stream: StreamItem, release: ReleaseInfo)], excluding id: String?) -> StreamItem? {
        ranked.first { $0.stream.isPlayable && $0.stream.id != id && verdict(CastMedia(release: $0.release)) == .plays }?.stream
    }
}
