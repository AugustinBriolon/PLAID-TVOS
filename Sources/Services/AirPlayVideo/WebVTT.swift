import Foundation

/// Subtitle lines as WebVTT, the only subtitle format an HLS stream carries to a TV (ADR 0060).
public enum WebVTT {
    /// A WebVTT file of these lines, on the film's own clock.
    public static func file(_ lines: [SubtitleLine]) -> String {
        // The stream's pictures are on the film's clock too: the map says both clocks start together.
        var text = "WEBVTT\nX-TIMESTAMP-MAP=MPEGTS:0,LOCAL:00:00:00.000\n"
        for line in lines where line.end > line.start {
            let body = clean(line.text)
            if body.isEmpty { continue }
            text += "\n\(timestamp(line.start)) --> \(timestamp(line.end))\n\(body)\n"
        }
        return text
    }

    /// `01:02:03.450`
    static func timestamp(_ seconds: Double) -> String {
        let milliseconds = Int((max(seconds, 0) * 1000).rounded())
        return String(format: "%02d:%02d:%02d.%03d", milliseconds / 3_600_000, milliseconds / 60000 % 60, milliseconds / 1000 % 60, milliseconds % 1000)
    }

    /// A line's text made safe for a cue: italics, bold and underline stay, any other tag goes, and nothing in it can
    /// end the cue early (a blank line) or be read as its timing (an arrow).
    static func clean(_ text: String) -> String {
        text.replacing(/<(?!\/?[ibu]>)[^>]*>/, with: "")
            .replacing(/&(?!(amp|lt|gt|nbsp);)/, with: "&amp;")
            .replacing("-->", with: "->")
            .split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// The words of an ASS or SSA line as Matroska stores it (`order,layer,style,name,margins…,effect,text`):
    /// styling codes go, their line breaks stay.
    static func plain(styledLine: String) -> String {
        let fields = styledLine.split(separator: ",", maxSplits: 8, omittingEmptySubsequences: false)
        return String(fields.count == 9 ? fields[8] : Substring(styledLine))
            .replacing(/\{[^}]*\}/, with: "")
            .replacing(/\\[Nn]/, with: "\n")
            .replacing("\\h", with: " ")
    }

    /// The lines of an SRT or WebVTT file, as extensions serve them.
    public static func lines(ofFile text: String) -> [SubtitleLine] {
        // Row by row, not block by block: files whose blank lines hold spaces, or that have none between lines, read
        // as one block, and an extension's file gave a single line (2026-12-17).
        let rows = text.replacing("\r\n", with: "\n").replacing("\r", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        let timings = rows.map { $0.firstMatch(of: /((?:\d+:)?\d+:\d+[.,]\d+)\s*-->\s*((?:\d+:)?\d+:\d+[.,]\d+)/) }
        var lines: [SubtitleLine] = []
        for (index, timing) in timings.enumerated() {
            guard let timing, let start = seconds(timing.output.1), let end = seconds(timing.output.2) else { continue }
            var body: [Substring] = []
            var next = index + 1
            while next < rows.count, timings[next] == nil, !rows[next].allSatisfy(\.isWhitespace) {
                body.append(rows[next])
                next += 1
            }
            // The next line's number, with no blank line before it.
            if next < rows.count, timings[next] != nil, let last = body.last, Int(last.trimmingCharacters(in: .whitespaces)) != nil { body.removeLast() }
            let text = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { lines.append(SubtitleLine(start: start, end: end, text: text)) }
        }
        return lines
    }

    private static func seconds(_ timestamp: Substring) -> Double? {
        let parts = timestamp.replacing(",", with: ".").split(separator: ":").map { Double($0) }
        guard parts.count >= 2, !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }
}

/// The two playlists that add one subtitle track to a film's HLS stream: a master playlist naming the film's own
/// playlist and the subtitles', and the subtitles' playlist, the film cut into WebVTT files of a minute.
public enum HLSSubtitles {
    public static let masterName = "master.m3u8"
    public static let playlistName = "subtitles.m3u8"
    /// Seconds of film per WebVTT file: a minute of lines is a handful of small reads, fetched when the TV gets there.
    public static let segmentDuration = 60.0

    public static func segmentName(_ index: Int) -> String { "subtitles\(index).vtt" }

    /// Fewer lines than this is not a film's subtitles: a track whose index lists one line (a muxer that indexes the
    /// picture only), or a one-line file, showed nothing on the TV (2026-12-17).
    public static let fewestLines = 3

    /// The index in a segment file's name; nil for any other name.
    public static func segmentIndex(_ name: String) -> Int? {
        guard name.hasPrefix("subtitles"), name.hasSuffix(".vtt") else { return nil }
        return Int(name.dropFirst(9).dropLast(4))
    }

    public static func segmentCount(duration: Double, segment: Double = segmentDuration) -> Int {
        max(Int((duration / segment).rounded(.up)), 1)
    }

    /// - Parameter language: as the file or the extension gives it (`fre`, `en`); left out when unknown.
    /// - Parameter codecs: the film's (`MP4Codecs`); a Chromecast refuses an HEVC film whose master playlist omits them.
    public static func master(videoPlaylist: String, name: String, language: String?, codecs: String? = nil) -> String {
        let label = name.replacing("\"", with: "'")
        let language = language.map { ",LANGUAGE=\"\($0.replacing("\"", with: ""))\"" } ?? ""
        return [
            "#EXTM3U",
            "#EXT-X-VERSION:7",
            "#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"subtitles\",NAME=\"\(label)\"\(language),DEFAULT=YES,AUTOSELECT=YES,FORCED=NO,URI=\"\(playlistName)\"",
            // The real bit rate is the film's, unknown before it is converted: one stream, so nothing is chosen on it.
            "#EXT-X-STREAM-INF:BANDWIDTH=8000000\(codecs.map { ",CODECS=\"\($0)\"" } ?? ""),SUBTITLES=\"subtitles\"",
            videoPlaylist,
            "",
        ].joined(separator: "\n")
    }

    /// - Parameter segment: seconds of film per file; shorter for lines read as the film converts, which a request
    ///   waits for.
    public static func playlist(duration: Double, segment: Double = segmentDuration) -> String {
        let count = segmentCount(duration: duration, segment: segment)
        var lines = ["#EXTM3U", "#EXT-X-VERSION:7", "#EXT-X-TARGETDURATION:\(Int(segment.rounded(.up)))", "#EXT-X-PLAYLIST-TYPE:VOD", "#EXT-X-MEDIA-SEQUENCE:0"]
        for index in 0..<count {
            let length = index + 1 < count ? segment : max(duration - Double(index) * segment, 0.001)
            lines.append("#EXTINF:\(String(format: "%.3f", length)),")
            lines.append(segmentName(index))
        }
        lines.append("#EXT-X-ENDLIST")
        return lines.joined(separator: "\n") + "\n"
    }

    /// The lines a segment's file holds: every one on screen during its minute, so one that spans two is in both.
    public static func lines(_ lines: [SubtitleLine], inSegment index: Int, segment: Double = segmentDuration) -> [SubtitleLine] {
        let start = Double(index) * segment
        return lines.filter { $0.start < start + segment && $0.end > start }
    }
}
