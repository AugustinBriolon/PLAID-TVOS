import Foundation

/// What the index of a Matroska film says: how to cut it for a TV, and where its subtitle lines are.
struct MatroskaIndex: Sendable {
    let plan: HLSPlan
    let head: MatroskaHead
    /// The file's Cues element, kept to look a subtitle track's lines up when one is chosen.
    let cues: Data
    let duration: Double
}

/// Fetches the few parts of a Matroska file that say where its keyframes are (`Matroska`), without downloading the
/// film: its start, then its Cues, usually at the end.
enum MatroskaIndexLoader {
    static func plan(for source: URL) async -> HLSPlan? { await index(for: source)?.plan }

    /// The film's index, or nil when the file is not Matroska, lists no keyframes, or cannot be read in parts.
    static func index(for source: URL) async -> MatroskaIndex? {
        do {
            guard let head = try await head(of: source), let duration = head.duration, let position = head.positions[Matroska.cues],
                  let length = Matroska.elementLength(try await bytes(of: source, from: position, count: 16)),
                  length < 64_000_000 else { return nil }
            let cues = try await bytes(of: source, from: position, count: length)
            guard let plan = HLSPlan(keyframes: Matroska.keyframes(cues: cues, head: head), duration: duration,
                                     frameDuration: head.frameDuration) else { return nil }
            return MatroskaIndex(plan: plan, head: head, cues: cues, duration: duration)
        } catch {
            return nil
        }
    }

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
