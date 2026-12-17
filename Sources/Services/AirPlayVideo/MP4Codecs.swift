import Foundation

/// A converted stream's codecs as an HLS master playlist names them (RFC 6381). Without them a Chromecast's player
/// guesses H.264 and refuses an HEVC stream that has subtitles: a Philips (TPM171E) answered `LOAD_FAILED` to that
/// master playlist and played the same one with the codecs named (2026-12-17).
public enum MP4Codecs {
    /// « hvc1.2.4.L120.90,mp4a.40.2 »; nil when the header holds no picture configuration this knows.
    public static func names(header: Data) -> String? {
        let video = FragmentedMP4Reader.configuration("avcC", in: header).flatMap(avc) ?? FragmentedMP4Reader.configuration("hvcC", in: header).flatMap(hevc)
        guard let video else { return nil }
        // The conversion's sound is always AAC-LC.
        return header.range(of: Data("mp4a".utf8)) == nil ? video : "\(video),mp4a.40.2"
    }

    /// Profile, constraints and level, as the configuration's first bytes give them.
    static func avc(_ configuration: Data) -> String? {
        let bytes = [UInt8](configuration)
        guard bytes.count > 3 else { return nil }
        return String(format: "avc1.%02X%02X%02X", bytes[1], bytes[2], bytes[3])
    }

    /// ISO 14496-15 annex E: profile space and number, compatibility flags in reverse bit order, tier and level, then the
    /// constraint bytes without the trailing zero ones.
    static func hevc(_ configuration: Data) -> String? {
        let bytes = [UInt8](configuration)
        guard bytes.count > 12 else { return nil }
        let space = ["", "A", "B", "C"][Int(bytes[1] >> 6)]
        let compatibility = bytes[2...5].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        var constraints = Array(bytes[6...11])
        while constraints.last == 0 { constraints.removeLast() }
        let tier = bytes[1] & 0x20 == 0 ? "L" : "H"
        return "hvc1.\(space)\(bytes[1] & 0x1F).\(String(compatibility.bitReversed, radix: 16, uppercase: true)).\(tier)\(bytes[12])"
            + constraints.map { "." + String($0, radix: 16, uppercase: true) }.joined()
    }
}

private extension UInt32 {
    var bitReversed: UInt32 { (0..<32).reduce(0) { $0 << 1 | (self >> $1 & 1) } }
}
