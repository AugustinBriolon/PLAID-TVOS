import CoreGraphics
import Foundation
import Vision

/// The lines of one subtitle track of a Matroska film, read from the film's bytes as the phone downloads them to
/// convert it (`SourceRelay`): for a track whose lines the file's index does not list, a compressed one, or a Blu-ray
/// track of pictures, read as text by Vision (ADR 0060). Lines are known for the parts of the film the conversion has
/// passed; a request for a part not reached yet waits for it.
final class FilmSubtitleTap: @unchecked Sendable {
    let track: MatroskaSubtitleTrack
    private let head: MatroskaHead
    private let state = NSCondition()
    private var lines: [SubtitleLine] = []
    /// Stretches of film whose lines are all known, as each download passed them.
    private var covered: [ClosedRange<Double>] = []
    private var pictures = 0, readPictures = 0
    /// Lines are made in the order the blocks come, off the downloads' threads: reading a picture takes a moment.
    private let work = DispatchQueue(label: "plaid.subtitles.tap")

    /// A line with no length written stays this long, or until the next one.
    private static let defaultLineDuration = 4.0
    /// How long a request waits for the conversion to reach the part it asks for.
    private static let wait: TimeInterval = 20

    init(track: MatroskaSubtitleTrack, head: MatroskaHead) {
        (self.track, self.head) = (track, head)
    }

    /// A reader for one download, from wherever it starts in the file.
    func reader(from offset: Int) -> Reader {
        Reader(tap: self, blocks: MatroskaBlockReader(tracks: [track.number], timecodeScale: head.timecodeScale))
    }

    final class Reader: @unchecked Sendable {
        private let tap: FilmSubtitleTap
        private var blocks: MatroskaBlockReader
        private var startedAt: Double?
        /// The last picture shown, kept until the next block says when it leaves.
        private var shown: (time: Double, picture: PGSPicture)?
        private var lastText: (time: Double, text: String)?

        fileprivate init(tap: FilmSubtitleTap, blocks: MatroskaBlockReader) {
            (self.tap, self.blocks) = (tap, blocks)
        }

        /// The download's next bytes, in order. Called on one thread at a time.
        func append(_ bytes: Data) {
            let found = blocks.append(bytes)
            let reached = blocks.reached
            tap.work.async { [self] in
                for block in found { take(block) }
                if let reached {
                    if startedAt == nil { startedAt = reached }
                    // Up to what the download passed, less the line still on screen, whose end is not known yet.
                    tap.cover((startedAt ?? reached)...max(reached - (shown == nil && lastText == nil ? 0 : 1), startedAt ?? reached))
                }
            }
        }

        private func take(_ block: FilmBlock) {
            if tap.track.isPicture {
                // Any next block ends the picture on screen, even one this cannot read.
                let picture = PGSPicture(block: block.data)
                if let shown, block.time > shown.time { tap.read(shown.picture, from: shown.time, to: block.time) }
                shown = picture.flatMap { $0.isEmpty ? nil : (block.time, $0) }
                return
            }
            guard let text = Matroska.subtitleText(block.data, track: tap.track) else { return }
            if let lastText, block.duration == nil { tap.add(SubtitleLine(start: lastText.time, end: min(block.time, lastText.time + defaultLineDuration), text: lastText.text)) }
            lastText = nil
            if let duration = block.duration {
                tap.add(SubtitleLine(start: block.time, end: block.time + duration, text: text))
            } else {
                lastText = (block.time, text)
            }
        }

        private var defaultLineDuration: Double { FilmSubtitleTap.defaultLineDuration }
    }

    typealias FilmBlock = MatroskaBlockReader.Block

    // MARK: - Lines

    private func add(_ line: SubtitleLine) {
        state.withLock {
            if !lines.contains(where: { $0.start == line.start && $0.text == line.text }) { lines.append(line) }
            state.broadcast()
        }
    }

    private func cover(_ range: ClosedRange<Double>) {
        state.withLock {
            var merged = range
            covered.removeAll { other in
                guard other.overlaps(merged) || abs(other.upperBound - merged.lowerBound) < 1 || abs(merged.upperBound - other.lowerBound) < 1 else { return false }
                merged = min(other.lowerBound, merged.lowerBound)...max(other.upperBound, merged.upperBound)
                return true
            }
            covered.append(merged)
            state.broadcast()
        }
    }

    /// The lines on screen in `range`, once the conversion has passed it or after a wait.
    func lines(in range: Range<Double>) -> [SubtitleLine] {
        let deadline = Date().addingTimeInterval(Self.wait)
        return state.withLock {
            // A conversion starts on the keyframe before a jump: its first lines may come a few seconds into a segment.
            while !covered.contains(where: { $0.lowerBound <= range.lowerBound + 8 && $0.upperBound >= range.upperBound }),
                  state.wait(until: deadline) {}
            return lines.filter { $0.start < range.upperBound && $0.end > range.lowerBound }.sorted { $0.start < $1.start }
        }
    }

    /// What was read so far, for the cast report.
    var summary: String {
        state.withLock { "\(lines.count) lines, \(readPictures)/\(pictures) pictures read, covered \(covered.map { "\(Int($0.lowerBound))–\(Int($0.upperBound)) s" })" }
    }

    // MARK: - Pictures

    private func read(_ picture: PGSPicture, from start: Double, to end: Double) {
        #if DEBUG
        defer { CastDiagnostics.shared.note("tap: picture at \(start) s → \(summary)") }
        #endif
        state.withLock { pictures += 1 }
        let text = picture.objects.compactMap { Self.text(of: $0, languages: languages) }.joined(separator: "\n")
        guard !text.isEmpty else { return }
        state.withLock { readPictures += 1 }
        add(SubtitleLine(start: start, end: end, text: text))
    }

    /// The words of one picture, line by line, as Vision reads them in the track's language.
    private static func text(of object: PGSPicture.Object, languages: [String]) -> String? {
        let space = CGColorSpaceCreateDeviceGray()
        guard let provider = CGDataProvider(data: Data(object.gray) as CFData),
              let image = CGImage(width: object.width, height: object.height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: object.width,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider, decode: nil,
                                  shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = languages
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let rows = (request.results ?? []).sorted { $0.boundingBox.minY > $1.boundingBox.minY }.compactMap { $0.topCandidates(1).first?.string }
        return rows.isEmpty ? nil : rows.joined(separator: "\n")
    }

    /// Vision's languages: the track's own first, then French and English.
    private var languages: [String] {
        let own: String? = switch track.language?.lowercased().prefix(3) {
        case "fre", "fra", "fr", "fr-": "fr-FR"
        case "eng", "en", "en-": "en-US"
        case "spa", "es", "es-": "es-ES"
        case "ger", "deu", "de", "de-": "de-DE"
        case "ita", "it", "it-": "it-IT"
        case "por", "pt", "pt-", "pob": "pt-BR"
        default: nil
        }
        return ([own].compactMap { $0 } + ["fr-FR", "en-US"]).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
