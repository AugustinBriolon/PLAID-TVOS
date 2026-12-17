import Foundation
import Testing
@testable import Plaid

struct MP4IndexTests {
    private func box(_ type: String, _ payload: Data) -> Data { words([payload.count + 8]) + Data(type.utf8) + payload }
    private func words(_ values: [Int]) -> Data {
        values.reduce(into: Data()) { data, value in withUnsafeBytes(of: UInt32(truncatingIfNeeded: value).bigEndian) { data.append(contentsOf: $0) } }
    }
    private func table(_ type: String, _ values: [Int], per entry: Int) -> Data { box(type, words([0, values.count / entry] + values)) }

    /// 100 pictures at 25 a second, in a track of 1,000 ticks a second; keyframes are pictures 1, 51 and 76.
    private func film(keyframes: Data, edits: Data = Data()) -> Data {
        let tables = box("stbl", table("stts", [60, 40, 40, 40], per: 2) + table("ctts", [50, 80, 50, 120], per: 2) + keyframes)
        func track(_ kind: String, _ content: Data) -> Data {
            box("trak", edits + box("mdia", box("mdhd", words([0, 0, 0, 1000, 4000, 0])) + box("hdlr", words([0, 0]) + Data(kind.utf8)) + box("minf", content)))
        }
        return box("moov", box("mvhd", words([0, 0, 0, 600, 2400])) + track("soun", Data()) + track("vide", tables))
    }

    @Test func theTablesGiveTheLengthTheBeatAndWhenEachKeyframeShows() throws {
        let index = try #require(MP4Index(moov: film(keyframes: table("stss", [1, 51, 76], per: 1))))
        #expect(index.duration == 4)
        #expect(index.frameDuration == 0.04)
        #expect(index.keyframes.map { ($0 * 1000).rounded() } == [80, 2120, 3120])
    }

    @Test func theEditListPutsTheFirstPictureAtZeroOrAfterAnEmptyStart() throws {
        let stss = table("stss", [1, 51, 76], per: 1)
        let cut = box("edts", box("elst", words([0, 1, 2400, 80, 65_536])))
        #expect(try #require(MP4Index(moov: film(keyframes: stss, edits: cut))).keyframes.map { ($0 * 1000).rounded() } == [0, 2040, 3040])
        let late = box("edts", box("elst", words([0, 2, 300, -1, 65_536, 2400, 80, 65_536])))
        #expect(try #require(MP4Index(moov: film(keyframes: stss, edits: late))).keyframes.map { ($0 * 1000).rounded() } == [500, 2540, 3540])
    }

    @Test func theBeatIsTheAverageStepNotTheMostFrequent() throws {
        let tables = box("stbl", table("stts", [70, 42, 30, 41], per: 2) + table("stss", [1, 51], per: 1))
        let track = box("trak", box("mdia", box("mdhd", words([0, 0, 0, 1000, 4170, 0])) + box("hdlr", words([0, 0]) + Data("vide".utf8)) + box("minf", tables)))
        let index = try #require(MP4Index(moov: box("moov", box("mvhd", words([0, 0, 0, 600, 2502])) + track)))
        #expect(index.frameDuration == 0.0417)
    }

    @Test func withoutAListEveryPictureIsAKeyframe() throws {
        #expect(try #require(MP4Index(moov: film(keyframes: Data()))).keyframes.count == 100)
    }

    @Test func aBoxCutShortOrWithoutPicturesGivesNothing() {
        #expect(MP4Index(moov: film(keyframes: Data()).prefix(200)) == nil)
        #expect(MP4Index(moov: box("moov", box("mvhd", words([0, 0, 0, 600, 2400])))) == nil)
        #expect(MP4Index(moov: Data("ftyp".utf8)) == nil)
    }
}
