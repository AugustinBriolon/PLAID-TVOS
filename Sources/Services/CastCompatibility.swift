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
    public static func pictureRefusedNotice(device: String, videoCodec: String, height: Int?) -> String {
        let format = [videoCodec.trimmingCharacters(in: .whitespaces).uppercased(), height.map { $0 >= 2000 ? "4K" : "\($0)p" }]
            .compactMap { $0 }.joined(separator: " ")
        return "« \(device) » ne peut pas afficher cette vidéo (\(format)). Choisissez une source 1080p, ou regardez ici."
    }
}
