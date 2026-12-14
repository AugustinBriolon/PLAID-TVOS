import Foundation

/// Whether the iPhone player offers Picture in Picture (ADR 0094). The film then goes to Apple's player through the
/// phone's own HLS conversion (the AirPlay video one): it needs a picture Apple's player decodes, a sound the phone
/// converts, a known length, and subtitles that can follow, since Apple's player cannot draw bitmap subtitles.
enum PictureInPictureEligibility {
    struct Film: Equatable {
        /// The picture and sound as libVLC read them; nil while the film still opens.
        var media: CastMedia?
        /// Seconds; 0 while unknown. The conversion cuts the whole film only once its length is known.
        var duration: Double
        /// libVLC's four-character code of the subtitle track shown; nil when subtitles are off or come from a file.
        var subtitleCodec: String?
    }

    /// libVLC's codes for subtitles drawn as pictures (Blu-ray PGS, DVD, DVB): Apple's player shows text only.
    static let bitmapSubtitles: Set<String> = ["pgs", "spu", "dvbs", "xsub"]

    static func isOffered(_ film: Film, playsElsewhere: Bool, isSupported: Bool) -> Bool {
        guard isSupported, !playsElsewhere, film.duration > 0, let media = film.media else { return false }
        guard media.codec == .h264 || media.codec == .hevc, media.hasConvertibleSound else { return false }
        if let codec = film.subtitleCodec, isBitmap(codec) { return false }
        return true
    }

    static func isBitmap(_ codec: String) -> Bool {
        bitmapSubtitles.contains(codec.trimmingCharacters(in: .whitespaces).lowercased())
    }
}
