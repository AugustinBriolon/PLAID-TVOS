import Foundation

/// The subtitles chosen in the player when a film goes to a TV: libVLC's id of the track, and the extension's file
/// when one was added.
struct AirPlaySubtitleChoice: Equatable, Sendable {
    let track: Int32
    let file: URL?
}

/// One subtitle track for a film sent to a TV: the two playlists that announce it and its WebVTT files, a minute of
/// film each, made when the TV asks for them (ADR 0060). The lines come from the film itself, each read on its own
/// where the file's index says it is, or from an extension's subtitle file.
final class AirPlaySubtitles: @unchecked Sendable {
    let name: String
    let language: String?

    private enum Origin {
        case film(URL, track: MatroskaSubtitleTrack, head: MatroskaHead, cues: [MatroskaSubtitleCue])
        case lines([SubtitleLine])
        /// Read from the film's bytes as the conversion downloads them (`SourceRelay`).
        case tap(FilmSubtitleTap)
    }

    /// The tap the conversion's downloads must go through, for lines read as the film converts.
    var tap: FilmSubtitleTap? {
        if case .tap(let tap) = origin { return tap }
        return nil
    }

    /// Seconds of film per WebVTT file: ten for lines read as the film converts, since a request waits for them.
    private var segment: Double { tap == nil ? HLSSubtitles.segmentDuration : 10 }

    private let origin: Origin
    private let duration: Double
    private let lock = NSLock()
    private var files: [Int: Data] = [:]
    private var clusterHeaders: [Int: Int] = [:]

    /// A line with no length written anywhere stays this long, or until the next one.
    private static let defaultLineDuration = 4.0
    /// Enough for any line of text with its block header.
    private static let blockBytes = 4096
    private static let parallelReads = 6

    /// Nil when the choice is neither a text track the film indexes nor a readable extension file.
    static func make(_ choice: AirPlaySubtitleChoice, source: URL, index: FilmIndex) async -> AirPlaySubtitles? {
        if let track = index.head.subtitleTracks.first(where: { $0.index == Int(choice.track) }), track.isReadableText || track.isPicture {
            let cues = Matroska.subtitleCues(cues: index.cues, head: index.head, track: track.number)
            // Lines the index lists, stored as they are, are read one by one wherever the film is; any other track as
            // the film converts: lines the index leaves out, compressed ones, and pictures read as text.
            if track.isReadableText, track.compression == nil, cues.count >= HLSSubtitles.fewestLines {
                CastDiagnostics.shared.note("subtitles: track \(choice.track) (\(track.codec)), \(cues.count) lines indexed")
                return AirPlaySubtitles(name: track.name ?? track.language ?? "Sous-titres", language: track.language,
                                        origin: .film(source, track: track, head: index.head, cues: cues), duration: index.duration)
            }
            CastDiagnostics.shared.note("subtitles: track \(choice.track) (\(track.codec)\(track.compression == nil ? "" : ", compressed")) "
                + "indexes \(cues.count) lines: read as the film converts")
            return AirPlaySubtitles(name: track.name ?? track.language ?? "Sous-titres", language: track.language,
                                    origin: .tap(FilmSubtitleTap(track: track, head: index.head)), duration: index.duration)
        }
        guard let file = choice.file else {
            let codec = index.head.subtitleTracks.first { $0.index == Int(choice.track) }?.codec ?? "not in the film"
            CastDiagnostics.shared.note("subtitles: track \(choice.track) (\(codec)) cannot go to the TV")
            return nil
        }
        guard let (data, response) = try? await URLSession.shared.data(from: file) else {
            CastDiagnostics.shared.note("subtitles: the extension's file could not be fetched")
            return nil
        }
        let lines = WebVTT.lines(ofFile: String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self))
        // What the file held, to tell a placeholder from a file this cannot read: its size, type and first line.
        CastDiagnostics.shared.note("subtitles: extension file, \(lines.count) lines, \(data.count) bytes, "
            + "\((response as? HTTPURLResponse)?.mimeType ?? "?"), first: \(lines.first.map { String($0.text.prefix(60)) } ?? "-")")
        return lines.count < HLSSubtitles.fewestLines ? nil : AirPlaySubtitles(name: "Sous-titres", language: nil, origin: .lines(lines), duration: index.duration)
    }

    private init(name: String, language: String?, origin: Origin, duration: Double) {
        (self.name, self.language, self.origin, self.duration) = (name, language, origin, duration)
    }

    /// What to send for one of the subtitle track's file names; nil for any other name. Called on a server thread,
    /// which waits while a minute of lines is read.
    func answer(for name: String, videoPlaylist: String, codecs: String?) -> AirPlayVideoStore.Answer? {
        switch name {
        case HLSSubtitles.masterName:
            let master = HLSSubtitles.master(videoPlaylist: videoPlaylist, name: self.name, language: language, codecs: codecs)
            return .text(Data(master.utf8), contentType: "application/vnd.apple.mpegurl")
        case HLSSubtitles.playlistName:
            return .text(Data(HLSSubtitles.playlist(duration: duration, segment: segment).utf8), contentType: "application/vnd.apple.mpegurl")
        default:
            guard let index = HLSSubtitles.segmentIndex(name), index >= 0,
                  index < HLSSubtitles.segmentCount(duration: duration, segment: segment) else { return nil }
            if let tap {
                let start = Double(index) * segment
                return .text(Data(WebVTT.file(tap.lines(in: start..<(start + segment))).utf8), contentType: "text/vtt")
            }
            return .text(file(index), contentType: "text/vtt")
        }
    }

    private func file(_ index: Int) -> Data {
        if let known = lock.withLock({ files[index] }) { return known }
        let done = DispatchSemaphore(value: 0)
        let result = Box()
        Task.detached { [self] in
            result.lines = await lines(inSegment: index)
            done.signal()
        }
        done.wait()
        let data = Data(WebVTT.file(result.lines ?? []).utf8)
        // A minute whose lines could not be read is asked again next time, never kept empty.
        if result.lines != nil { lock.withLock { files[index] = data } }
        return data
    }

    private final class Box: @unchecked Sendable { var lines: [SubtitleLine]? }

    /// Nil when a read failed.
    private func lines(inSegment index: Int) async -> [SubtitleLine]? {
        let start = Double(index) * HLSSubtitles.segmentDuration
        switch origin {
        case .lines(let lines):
            return HLSSubtitles.lines(lines, inSegment: index)
        case .tap(let tap):
            return tap.lines(in: start..<(start + segment))
        case .film(let source, let track, let head, let cues):
            // A line that began up to a default length before this minute may still be on screen in it.
            let wanted = cues.indices.filter { cues[$0].time < start + HLSSubtitles.segmentDuration && cues[$0].time + (cues[$0].duration ?? 30) > start }
            var read: [SubtitleLine] = []
            var failed = 0
            for batch in stride(from: 0, to: wanted.count, by: Self.parallelReads).map({ wanted[$0..<min($0 + Self.parallelReads, wanted.count)] }) {
                await withTaskGroup(of: SubtitleLine?.self) { group in
                    for position in batch {
                        let next = position + 1 < cues.count ? cues[position + 1].time : nil
                        group.addTask { await self.line(cues[position], next: next, source: source, track: track, head: head) }
                    }
                    for await line in group {
                        if let line { read.append(line) } else { failed += 1 }
                    }
                }
            }
            CastDiagnostics.shared.note("subtitles: minute \(index), \(read.count) lines read, \(failed) not read")
            if failed > 0, read.isEmpty { return nil }
            return HLSSubtitles.lines(read.sorted { $0.start < $1.start }, inSegment: index)
        }
    }

    private func line(_ cue: MatroskaSubtitleCue, next: Double?, source: URL, track: MatroskaSubtitleTrack, head: MatroskaHead) async -> SubtitleLine? {
        do {
            var header = lock.withLock { clusterHeaders[cue.cluster] }
            if header == nil {
                header = Matroska.clusterHeaderLength(try await MatroskaIndexLoader.bytes(of: source, from: cue.cluster, count: 16))
                lock.withLock { clusterHeaders[cue.cluster] = header }
            }
            guard let header else { return nil }
            let bytes = try await MatroskaIndexLoader.bytes(of: source, from: cue.cluster + header + cue.relative, count: Self.blockBytes)
            guard let block = Matroska.subtitleBlock(bytes, track: track, head: head) else { return nil }
            let length = cue.duration ?? block.duration ?? min(Self.defaultLineDuration, (next ?? .infinity) - cue.time)
            return SubtitleLine(start: cue.time, end: cue.time + max(length, 0.2), text: block.text)
        } catch {
            return nil
        }
    }
}
