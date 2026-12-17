import Foundation

/// What a film in an MP4 file says of its length and keyframes, read from its `moov` box: the same plan a Matroska
/// film's Cues give (`HLSPlan`). Without it such a film could not go to a TV as a whole film (a tester's two casts
/// ended on « no keyframe index », 2026-12-17).
public struct MP4Index: Equatable, Sendable {
    /// In seconds.
    public let duration: Double
    /// The picture's keyframes, in seconds, on the film's clock.
    public let keyframes: [Double]
    /// Seconds between two frames, on average: a file remuxed from Matroska alternates steps of 41 and 42 ms.
    public let frameDuration: Double?

    /// Nil when the box holds no picture track with its sample tables (a fragmented file, for one).
    public init?(moov data: Data) {
        guard data.fourCC(at: 4) == "moov", let size = data.uint32(at: 0), Int(size) <= data.count else { return nil }
        let moov = MP4Box(type: "moov", data: data, headerLength: 8)
        guard let movie = moov.child("mvhd").flatMap({ Self.clock($0.payload) }),
              let track = moov.children.first(where: { $0.type == "trak" && $0.child("mdia")?.child("hdlr")?.payload.fourCC(at: 8) == "vide" }),
              let media = track.child("mdia"), let clock = media.child("mdhd").flatMap({ Self.clock($0.payload) }),
              let table = media.child("minf")?.child("stbl"), let steps = table.child("stts").map({ Self.pairs($0.payload) }),
              !steps.isEmpty else { return nil }
        duration = movie.duration / movie.timescale
        let frames = steps.reduce((count: 0, ticks: 0)) { ($0.count + $1.count, $0.ticks + $1.count * $1.value) }
        frameDuration = frames.count > 0 ? Double(frames.ticks) / Double(frames.count) / clock.timescale : nil
        let shift = Self.editShift(track.child("edts")?.child("elst")?.payload, movie: movie.timescale, media: clock.timescale)
        let offsets = table.child("ctts").map { Self.pairs($0.payload) } ?? []
        // No list of keyframes: every picture is one.
        let samples = table.child("stss").map { Self.numbers($0.payload) } ?? Array(1...max(frames.count, 1))
        keyframes = Self.times(of: samples, steps: steps, offsets: offsets).map { $0 / clock.timescale + shift }
    }

    private typealias Run = (count: Int, value: Int)

    /// When each of `samples` (counted from 1, in order) is shown, in the track's ticks.
    private static func times(of samples: [Int], steps: [Run], offsets: [Run]) -> [Double] {
        var times: [Double] = []
        var (step, stepStart, decode) = (0, 1, 0)
        var (offset, offsetStart) = (0, 1)
        for sample in samples {
            while step < steps.count, sample >= stepStart + steps[step].count {
                decode += steps[step].count * steps[step].value
                stepStart += steps[step].count
                step += 1
            }
            guard step < steps.count else { break }
            while offset < offsets.count, sample >= offsetStart + offsets[offset].count {
                offsetStart += offsets[offset].count
                offset += 1
            }
            let shown = offset < offsets.count ? offsets[offset].value : 0
            times.append(Double(decode + (sample - stepStart) * steps[step].value + shown))
        }
        return times
    }

    /// Seconds the track's edit list moves its pictures by: an empty start, then the first tick shown.
    private static func editShift(_ list: Data?, movie: Double, media: Double) -> Double {
        guard let list, let count = list.uint32(at: 4) else { return 0 }
        let isWide = list.first == 1
        var shift = 0.0
        for entry in 0..<min(Int(count), 2) {
            let at = 8 + entry * (isWide ? 20 : 12)
            guard let length = isWide ? list.uint64(at: at).map(Double.init) : list.uint32(at: at).map(Double.init),
                  let start = isWide ? list.uint64(at: at + 8).map({ Int64(bitPattern: $0) }) : list.uint32(at: at + 4).map({ Int64(Int32(bitPattern: $0)) })
            else { break }
            guard start < 0 else { return shift - Double(start) / media }
            shift += length / movie
        }
        return shift
    }

    /// `mvhd` and `mdhd`: ticks a second, and the length in ticks.
    private static func clock(_ payload: Data) -> (timescale: Double, duration: Double)? {
        let isWide = payload.first == 1
        guard let timescale = payload.uint32(at: isWide ? 20 : 12), timescale > 0,
              let duration = isWide ? payload.uint64(at: 24).map(Double.init) : payload.uint32(at: 16).map(Double.init) else { return nil }
        return (Double(timescale), duration)
    }

    /// `stts` and `ctts`: runs of samples with the same value (signed: composition offsets may be negative).
    private static func pairs(_ payload: Data) -> [Run] {
        let words = numbers(payload)
        return stride(from: 0, to: words.count - 1, by: 2).map { (words[$0], Int(Int32(truncatingIfNeeded: words[$0 + 1]))) }
    }

    /// The 32-bit numbers after a table's header. Read in one pass: a film lists a hundred thousand.
    private static func numbers(_ payload: Data) -> [Int] {
        payload.dropFirst(8).withUnsafeBytes { raw in
            stride(from: 0, to: raw.count - 3, by: 4).map { Int(UInt32(bigEndian: raw.loadUnaligned(fromByteOffset: $0, as: UInt32.self))) }
        }
    }
}
