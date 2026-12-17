import Foundation
import Testing
@testable import Plaid

/// Taken from a 20-picture film encoded by x265 (Main, reordered B-frames, open groups of 8).
struct HEVCPictureOrderTests {
    private static let hvcC = Data(hex: "0101600000009000000000001ef000fcfdf8f800000f02a10001002842010101600000030090000003000003001ea020810596566924caf0168080000003008000000c84a2000100074401c172b42240")

    /// The first slice of each picture, in decode order, and when ffprobe says the picture shows.
    private static let slices: [(String, shown: Int)] = [
        ("2801af1d80bc61be11a4", 0), ("0201d0195f844639af25", 3), ("0201e04497e18490fec5", 2), ("0001e024fffa2c2980fe", 1),
        ("0201d0389275f711018e", 7), ("0201e0a225d57dc61240", 5), ("0001e086ff5f48b0a6fa", 4), ("0001e0c22d7fdc614cfa", 6),
        ("2a01ac205c897188b4ac", 8), ("0201d0694be1118e405c", 13), ("0201e1649d78612cfece", 11), ("0001e124f55fa2c298fe", 9),
        ("0001e144d75fa2c288fe", 10), ("0001e186b7fd461440fe", 12), ("2a01ac404b237188bc5b", 16), ("1201e1e22557fdc61240", 15),
        ("1001e1c6f5ff48b0a6fe", 14), ("0201d0995f84318ec0ab", 19), ("0201e24497e184b0fee2", 18), ("0001e224fffa2c2980fc", 17),
    ]

    private static func sample(_ hex: String) -> Data { Data([0, 0, 0, UInt8(hex.count / 2)]) + Data(hex: hex) }

    @Test func theDisplayOrderOfRealPicturesIsRead() throws {
        var order = try #require(HEVCPictureOrder(hvcC: Self.hvcC))
        let counts = Self.slices.map { order.order(of: Self.sample($0.0)) }
        #expect(counts.map { $0?.0 } == Self.slices.map(\.shown))
        #expect(counts.map { $0?.isIDR } == [true] + Array(repeating: false, count: 19))
    }

    @Test func theOrderCountCarriesOverItsLowBitsWrapping() throws {
        // 8 low bits (up to 255): after 250, 2 means 258; a picture no other refers to moves nothing.
        var order = try #require(HEVCPictureOrder(hvcC: Self.hvcC))
        _ = order.order(of: Self.sample(Self.slices[0].0))
        #expect(order.count(lsb: 120, restarts: false, isReference: true) == 120)
        #expect(order.count(lsb: 240, restarts: false, isReference: true) == 240)
        #expect(order.count(lsb: 2, restarts: false, isReference: false) == 258)
        #expect(order.count(lsb: 244, restarts: false, isReference: false) == 244)
    }

    @Test func aConfigurationWithoutParameterSetsOrAnEmptySampleGivesNothing() throws {
        #expect(HEVCPictureOrder(hvcC: Data(count: 40)) == nil)
        #expect(HEVCPictureOrder(hvcC: Self.hvcC.prefix(30)) == nil)
        var order = try #require(HEVCPictureOrder(hvcC: Self.hvcC))
        #expect(order.order(of: Data()) == nil)
    }
}
