import Foundation
import Testing
@testable import Plaid

/// Taken from a real film (1080p H.264 High, reordered B-frames) as libVLC passes it through.
struct H264PictureOrderTests {
    private static let avcC = Data(hex: "01640029ffe1001c67640029acc8501e019ec05a808080a000007d2000177011e30632c001000568e93b2c8bfdf8f800")

    /// The first slice of six pictures after an IDR picture, in decode order, with a 4-byte length prefix.
    private static let slices = [
        "658884002652ffebffe2bfe11583", "419a23b62e52ffa515d90b45ceed", "419e41bc7297d03ecf19887984b6",
        "019e62352e52ffeb093402b50620", "019e62b52e52ff241f072df9def4", "019e63352e52ff572b373accdd8d",
    ].map { slice in Data([0, 0, 0, UInt8(slice.count / 2)]) + Data(hex: slice) }

    @Test func theDisplayOrderOfRealPicturesIsRead() throws {
        var order = try #require(H264PictureOrder(avcC: Self.avcC))
        var counts: [(Int, isIDR: Bool)] = []
        for slice in Self.slices {
            let count = order.order(of: slice)
            counts.append(try #require(count))
        }
        #expect(counts.map(\.isIDR) == [true, false, false, false, false, false])
        // As an independent bit-level decode of these slice headers gives them.
        #expect(counts.map(\.0) == [0, 14, 6, 8, 10, 12])
    }

    @Test func theOrderCountCarriesOverItsLowBitsWrapping() throws {
        // 7 low bits (up to 127): after 120 on a reference picture, 2 means 130; a non-reference one moves nothing.
        var order = try #require(H264PictureOrder(avcC: Self.avcC))
        _ = order.order(of: Self.slices[0])
        #expect(order.count(lsb: 60, isIDR: false, isReference: true) == 60)
        #expect(order.count(lsb: 120, isIDR: false, isReference: true) == 120)
        #expect(order.count(lsb: 2, isIDR: false, isReference: false) == 130)
        #expect(order.count(lsb: 4, isIDR: false, isReference: true) == 132)
        #expect(order.count(lsb: 0, isIDR: true, isReference: true) == 0)
    }

    @Test func aSampleWithoutAPictureSliceHasNoOrder() throws {
        var order = try #require(H264PictureOrder(avcC: Self.avcC))
        let seiOnly = Data([0, 0, 0, 3, 0x06, 0x05, 0x80])
        let count = order.order(of: seiOnly)
        #expect(count == nil)
    }

    @Test func anUnsupportedConfigurationIsRefused() {
        #expect(H264PictureOrder(avcC: Data([1, 0x64, 0, 0x29])) == nil)
    }

    @Test func exponentialGolombCodesReadAcrossEmulationPrevention() {
        // 1 → 0, 010 → 1, 011 → 2, 00100 → 3; then 4 spare bits, and bytes 00 00 03 01 read as 00 00 01.
        var reader = BitReader(rbsp: [0b1010_0110, 0b0100_0000, 0, 0, 3, 1])
        #expect([reader.golomb(), reader.golomb(), reader.golomb(), reader.golomb()] == [0, 1, 2, 3])
        _ = reader.bits(4)
        #expect(reader.bits(24) == 1)
    }
}

private extension Data {
    init(hex: String) {
        self.init(stride(from: 0, to: hex.count, by: 2).map { offset in
            let start = hex.index(hex.startIndex, offsetBy: offset)
            return UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16) ?? 0
        })
    }

    @Test func theDisplayOrderStepIsTwoUntilAnOddGapProvesOne() {
        // x264 with reordered frames, in decode order: 0, 6, 2, 4, 12. Every gap is even.
        var step = 2
        var previous: Int?
        for order in [0, 6, 2, 4, 12, 8, 10, 0] {
            step = FragmentedMP4Reader.orderStep(after: previous, order, known: step)
            previous = order
        }
        #expect(step == 2)
        // Apple's encoder, one per frame.
        #expect(FragmentedMP4Reader.orderStep(after: 0, 1, known: 2) == 1)
        #expect(FragmentedMP4Reader.orderStep(after: nil, 0, known: 2) == 2)
        #expect(FragmentedMP4Reader.orderStep(after: 1, 4, known: 1) == 1, "once proven, it stays")
    }
}
