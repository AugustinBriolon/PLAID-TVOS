import Foundation

/// A subtitle track of a Matroska film, as its Tracks element describes it.
public struct MatroskaSubtitleTrack: Equatable, Sendable {
    /// The number its blocks and cue points carry.
    public let number: UInt64
    /// Its place among all the file's tracks, from 0: the id libVLC gives the track.
    public let index: Int
    /// `S_TEXT/UTF8`, `S_TEXT/ASS`, `S_HDMV/PGS`…
    public let codec: String
    public let language: String?
    public let name: String?
    /// Its blocks are stored compressed or encrypted.
    public let isEncoded: Bool
    /// How its blocks are compressed, when they are and this code can undo it; nil for plain blocks or anything else.
    public var compression: MatroskaCompression?

    /// Lines of text this code can turn into WebVTT.
    public var isReadableText: Bool { isReadable && (codec == "S_TEXT/UTF8" || isStyled) }
    /// Blu-ray subtitles: pictures of the lines, read as text on the phone before they go to a TV (ADR 0060).
    public var isPicture: Bool { isReadable && codec == "S_HDMV/PGS" }
    /// Plain blocks, or blocks compressed in a way this code undoes; encrypted ones are not.
    var isReadable: Bool { !isEncoded || compression != nil }
    var isStyled: Bool { codec == "S_TEXT/ASS" || codec == "S_TEXT/SSA" || codec == "S_ASS" || codec == "S_SSA" }
}

/// A track's block compression (ContentCompression): zlib, which mkvmerge applies to subtitle tracks, or header
/// stripping, where bytes every block starts with are left out of each.
public enum MatroskaCompression: Equatable, Sendable {
    case zlib
    case headerStripping(Data)

    /// The block as it was before compression; nil when it does not inflate.
    public func expand(_ block: Data) -> Data? {
        switch self {
        case .headerStripping(let header):
            return header + block
        case .zlib:
            // Apple's zlib is raw DEFLATE: the two-byte zlib header goes first, and the checksum is not read.
            guard block.count > 2 else { return nil }
            return try? (Data(block.dropFirst(2)) as NSData).decompressed(using: .zlib) as Data
        }
    }
}

/// Where one subtitle line sits in the file, from the Cues element: muxers index every line of a subtitle track by
/// default, so a line is a small ranged read and the film itself is never downloaded for its subtitles (ADR 0060).
public struct MatroskaSubtitleCue: Equatable, Sendable {
    /// In seconds from the start of the film.
    public let time: Double
    /// In seconds, when the cue point says.
    public let duration: Double?
    /// File offset of the cluster that holds the line.
    public let cluster: Int
    /// Offset of the line's block from the start of the cluster's content.
    public let relative: Int
}

/// One subtitle line, ready for a WebVTT file.
public struct SubtitleLine: Equatable, Sendable {
    public let start: Double
    public let end: Double
    public let text: String

    public init(start: Double, end: Double, text: String) {
        (self.start, self.end, self.text) = (start, end, text)
    }
}

extension Matroska {
    static func subtitleTrack(_ bytes: [UInt8], _ fields: [EBMLElement], number: UInt64, index: Int) -> MatroskaSubtitleTrack {
        func string(_ id: UInt32) -> String? {
            fields.first { $0.id == id }.map { String(decoding: bytes[$0.payload].prefix { $0 != 0 }, as: UTF8.self) }
        }
        // 0x22B59C: Language, 0x22B59D: LanguageBCP47, 0x536E: Name, 0x86: CodecID, 0x6D80: ContentEncodings.
        let encodings = fields.first { $0.id == 0x6D80 }
        return MatroskaSubtitleTrack(number: number, index: index, codec: string(0x86) ?? "", language: string(0x22_B59D) ?? string(0x22_B59C),
                                     name: string(0x536E), isEncoded: encodings != nil,
                                     compression: encodings.flatMap { compression(bytes, $0) })
    }

    /// One ContentEncoding (0x6240) that compresses blocks (scope 1, the default) with zlib (algorithm 0, the default)
    /// or header stripping (3); nil for encryption, several encodings, or another algorithm.
    static func compression(_ bytes: [UInt8], _ encodings: EBMLElement) -> MatroskaCompression? {
        let list = EBML.children(of: bytes, in: encodings.payload).filter { $0.id == 0x6240 }
        guard list.count == 1, let encoding = list.first else { return nil }
        let fields = EBML.children(of: bytes, in: encoding.payload)
        func value(_ id: UInt32, in fields: [EBMLElement]) -> UInt64? { fields.first { $0.id == id }.map { EBML.unsigned(bytes, $0.payload) } }
        // 0x5032: ContentEncodingScope (1: blocks), 0x5033: ContentEncodingType (0: compression), 0x5034: ContentCompression.
        guard (value(0x5032, in: fields) ?? 1) & 1 == 1, (value(0x5033, in: fields) ?? 0) == 0,
              let compression = fields.first(where: { $0.id == 0x5034 }) else { return nil }
        let settings = EBML.children(of: bytes, in: compression.payload)
        // 0x4254: ContentCompAlgo, 0x4255: ContentCompSettings.
        switch value(0x4254, in: settings) ?? 0 {
        case 0: return .zlib
        case 3: return settings.first { $0.id == 0x4255 }.map { .headerStripping(Data(bytes[$0.payload])) }
        default: return nil
        }
    }

    /// The lines of `track` the Cues element lists, in film order. Lines whose cue point does not say where the block
    /// is in its cluster are left out.
    /// shortcut: such files (old muxers) get no subtitles on the TV, read the whole cluster if they turn up.
    public static func subtitleCues(cues: Data, head: MatroskaHead, track: UInt64) -> [MatroskaSubtitleCue] {
        let bytes = [UInt8](cues)
        guard let cues = EBML.children(of: bytes, in: 0..<bytes.count).first(where: { $0.id == Self.cues }) else { return [] }
        let seconds = head.timecodeScale / 1_000_000_000
        var lines: [MatroskaSubtitleCue] = []
        for point in EBML.children(of: bytes, in: cues.payload) where point.id == 0xBB && point.isComplete {
            let fields = EBML.children(of: bytes, in: point.payload)
            guard let time = fields.first(where: { $0.id == 0xB3 }) else { continue }
            for position in fields where position.id == 0xB7 {
                let parts = EBML.children(of: bytes, in: position.payload)
                func value(_ id: UInt32) -> UInt64? { parts.first { $0.id == id }.map { EBML.unsigned(bytes, $0.payload) } }
                // 0xF7: CueTrack, 0xF1: CueClusterPosition, 0xF0: CueRelativePosition, 0xB2: CueDuration.
                guard value(0xF7) == track, let cluster = value(0xF1), let relative = value(0xF0) else { continue }
                lines.append(MatroskaSubtitleCue(time: Double(EBML.unsigned(bytes, time.payload)) * seconds,
                                                 duration: value(0xB2).map { Double($0) * seconds },
                                                 cluster: head.segmentStart + Int(cluster), relative: Int(relative)))
            }
        }
        return lines.sorted { $0.time < $1.time }
    }

    /// How many bytes a cluster's own header takes (its id and size): its content, which cue positions count from,
    /// starts right after.
    public static func clusterHeaderLength(_ start: Data) -> Int? {
        let bytes = [UInt8](start)
        return EBML.children(of: bytes, in: 0..<bytes.count).first { $0.id == cluster }?.payload.lowerBound
    }

    /// The text and length (in seconds, when the block says) of the subtitle block these bytes open: a BlockGroup or
    /// a SimpleBlock of `track`. Nil for anything else, or a block cut short.
    public static func subtitleBlock(_ data: Data, track: MatroskaSubtitleTrack, head: MatroskaHead) -> (text: String, duration: Double?)? {
        let bytes = [UInt8](data)
        guard let element = EBML.children(of: bytes, in: 0..<bytes.count).first, element.isComplete else { return nil }
        var block = element
        var duration: Double?
        if element.id == 0xA0 {
            let fields = EBML.children(of: bytes, in: element.payload)
            guard let inner = fields.first(where: { $0.id == 0xA1 }) else { return nil }
            block = inner
            duration = fields.first { $0.id == 0x9B }.map { Double(EBML.unsigned(bytes, $0.payload)) * head.timecodeScale / 1_000_000_000 }
        } else if element.id != 0xA3 {
            return nil
        }
        // A block: the track number (one byte up to 127), two bytes of time, one of flags, then the line.
        let payload = block.payload
        guard payload.count > 4, bytes[payload.lowerBound] & 0x80 != 0, UInt64(bytes[payload.lowerBound] & 0x7F) == track.number else { return nil }
        guard let text = Self.subtitleText(Data(bytes[(payload.lowerBound + 4)..<payload.upperBound]), track: track) else { return nil }
        return (text, duration)
    }

    /// A text block's line: expanded when the track compresses its blocks, without ASS styling.
    public static func subtitleText(_ block: Data, track: MatroskaSubtitleTrack) -> String? {
        guard let block = track.compression.map({ $0.expand(block) }) ?? block else { return nil }
        let raw = String(decoding: block, as: UTF8.self)
        return track.isStyled ? WebVTT.plain(styledLine: raw) : raw
    }
}
