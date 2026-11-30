import Foundation

/// Fetches the few parts of a Matroska file that say where its keyframes are (`Matroska`), without downloading the
/// film: its start, then its Cues, usually at the end.
enum MatroskaIndexLoader {
    /// The film's plan, or nil when the file is not Matroska, lists no keyframes, or cannot be read in parts.
    static func plan(for source: URL) async -> HLSPlan? {
        do {
            guard var head = Matroska.head(try await bytes(of: source, from: 0, count: 512_000)) else { return nil }
            for id in [Matroska.info, Matroska.tracks] where head.duration == nil || head.videoTrack == nil {
                guard let position = head.positions[id] else { continue }
                Matroska.read(try await bytes(of: source, from: position, count: 256_000), into: &head)
            }
            guard let duration = head.duration, let position = head.positions[Matroska.cues],
                  let length = Matroska.elementLength(try await bytes(of: source, from: position, count: 16)),
                  length < 64_000_000 else { return nil }
            let cues = try await bytes(of: source, from: position, count: length)
            return HLSPlan(keyframes: Matroska.keyframes(cues: cues, head: head), duration: duration, frameDuration: head.frameDuration)
        } catch {
            return nil
        }
    }

    private static func bytes(of source: URL, from offset: Int, count: Int) async throws -> Data {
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
