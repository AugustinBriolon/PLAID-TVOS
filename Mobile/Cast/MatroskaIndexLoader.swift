import Foundation

/// What a film's index says: how to cut it for a TV, and where its subtitle lines are.
struct FilmIndex: Sendable {
    let plan: HLSPlan
    /// Empty for an MP4 file, whose own subtitle tracks are not read.
    var head = MatroskaHead()
    /// A Matroska file's Cues element, kept to look a subtitle track's lines up when one is chosen.
    var cues = Data()
    let duration: Double
}

/// Fetches the few parts of a film's file that say where its keyframes are, without downloading the film: a Matroska
/// file's start, then its Cues, usually at the end (`Matroska`); an MP4 file's `moov` box (`MP4Index`).
enum MatroskaIndexLoader {
    static func plan(for source: URL) async -> HLSPlan? { await index(for: source)?.plan }

    /// The film's index, or nil when the file is neither Matroska nor MP4, lists no keyframes, or cannot be read in parts.
    /// Read once per film: the player reads it ahead (`prefetch`), so a TV picked later starts without it.
    static func index(for source: URL) async -> FilmIndex? {
        await KnownIndexes.shared.index(for: source) { await read(source) }
    }

    /// Reads the index while the film plays on the phone: AirPlay video and a Chromecast need it first, and it took
    /// 1.5 s of the 7.7 s before the Frame played (the owner's report, 2026-12-19). A few hundred kilobytes from the
    /// film's own host, which streams the film anyway.
    static func prefetch(_ source: URL) {
        guard source.scheme == "http" || source.scheme == "https" else { return }
        Task.detached(priority: .utility) { _ = await index(for: source) }
    }

    private static func read(_ source: URL) async -> FilmIndex? {
        do {
            guard let head = try await head(of: source) else { return try await mp4Index(of: source) }
            guard let duration = head.duration, let position = head.positions[Matroska.cues],
                  let length = Matroska.elementLength(try await bytes(of: source, from: position, count: 16)),
                  length < 64_000_000 else { return nil }
            let cues = try await bytes(of: source, from: position, count: length)
            guard let plan = HLSPlan(keyframes: Matroska.keyframes(cues: cues, head: head), duration: duration,
                                     frameDuration: head.frameDuration) else { return nil }
            return FilmIndex(plan: plan, head: head, cues: cues, duration: duration)
        } catch {
            return nil
        }
    }

    /// The `moov` box sits before the pictures or after them: the boxes are skipped one by one, by their size.
    private static func mp4Index(of source: URL) async throws -> FilmIndex? {
        var offset = 0
        for _ in 0..<maximumBoxes {
            let header = try await bytes(of: source, from: offset, count: 16)
            guard let short = header.uint32(at: 0), let type = header.fourCC(at: 4) else { return nil }
            if offset == 0, type != "ftyp" { return nil }
            let length = short == 1 ? Int(clamping: header.uint64(at: 8) ?? 0) : Int(short)
            guard length >= 8 else { return nil }
            if type == "moov" {
                guard length < 64_000_000, let index = MP4Index(moov: try await bytes(of: source, from: offset, count: length)),
                      let plan = HLSPlan(keyframes: index.keyframes, duration: index.duration, frameDuration: index.frameDuration) else { return nil }
                return FilmIndex(plan: plan, duration: index.duration)
            }
            offset += length
        }
        return nil
    }

    /// A film's file has a handful of boxes before its `moov`.
    private static let maximumBoxes = 12

    /// What the start of the file says of the film, without its index; nil when it is not Matroska or cannot be read.
    static func head(for source: URL) async -> MatroskaHead? { try? await head(of: source) }

    private static func head(of source: URL) async throws -> MatroskaHead? {
        guard var head = Matroska.head(try await bytes(of: source, from: 0, count: 512_000)) else { return nil }
        for id in [Matroska.info, Matroska.tracks] where head.duration == nil || head.videoTrack == nil {
            guard let position = head.positions[id] else { continue }
            Matroska.read(try await bytes(of: source, from: position, count: 256_000), into: &head)
        }
        return head
    }

    /// `count` bytes of the file from `offset`, read on their own (a ranged request for a film on a server).
    static func bytes(of source: URL, from offset: Int, count: Int) async throws -> Data {
        if source.isFileURL {
            let file = try FileHandle(forReadingFrom: source)
            defer { try? file.close() }
            try file.seek(toOffset: UInt64(offset))
            return try file.read(upToCount: count) ?? Data()
        }
        var request = URLRequest(url: source)
        request.setValue("bytes=\(offset)-\(offset + count - 1)", forHTTPHeaderField: "Range")
        let (data, response) = try await URLSession.shared.data(for: request)
        // A server that ignores the range would send the whole film.
        guard (response as? HTTPURLResponse)?.statusCode == 206 else { throw URLError(.badServerResponse) }
        return data
    }
}

/// The index of the last films read, or being read: asked twice, it is read once.
private actor KnownIndexes {
    static let shared = KnownIndexes()
    private var indexes: [URL: Task<FilmIndex?, Never>] = [:]
    private var order: [URL] = []
    /// A film and the next episode or two: the rest is read again if it ever comes back.
    private static let kept = 3

    func index(for source: URL, read: @escaping @Sendable () async -> FilmIndex?) async -> FilmIndex? {
        if let known = indexes[source] { return await known.value }
        let task = Task { await read() }
        indexes[source] = task
        order.append(source)
        if order.count > Self.kept { indexes[order.removeFirst()] = nil }
        let index = await task.value
        // A failed read (the link dropped for a moment) is tried again the next time.
        if index == nil, indexes[source] == task { indexes[source] = nil; order.removeAll { $0 == source } }
        return index
    }
}
