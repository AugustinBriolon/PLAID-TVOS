import Foundation
import Testing
@testable import Plaid

struct MP4CodecsTests {
    private func header(_ entry: String, _ configuration: String) -> Data {
        func box(_ type: String, _ payload: Data) -> Data { withUnsafeBytes(of: UInt32(payload.count + 8).bigEndian) { Data($0) } + Data(type.utf8) + payload }
        return box("ftyp", Data("iso5".utf8)) + box("moov", box(entry, Data(count: 78) + box(configuration == "" ? "free" : String(entry == "hvc1" ? "hvcC" : "avcC"), Data(hex: configuration))) + box("mp4a", Data(count: 28)))
    }

    @Test func anHEVCStreamIsNamedAsThePlayerWantsIt() {
        // From an x265 Main 10 film (level 4), named so by ffprobe and played by a Philips Chromecast (2026-12-17).
        #expect(MP4Codecs.names(header: header("hvc1", "01022000000090000000000078f000fcfdfafa00000f04")) == "hvc1.2.4.L120.90,mp4a.40.2")
        // x265 Main, level 3.
        #expect(MP4Codecs.hevc(Data(hex: "0101600000009000000000001ef000fcfdf8f800000f02")) == "hvc1.1.6.L30.90")
    }

    @Test func anH264StreamGivesItsProfileAndLevel() {
        #expect(MP4Codecs.names(header: header("avc1", "01640029ffe1001c67640029")) == "avc1.640029,mp4a.40.2")
    }

    @Test func aHeaderWithoutAPictureConfigurationNamesNothing() {
        #expect(MP4Codecs.names(header: header("avc1", "")) == nil)
        #expect(MP4Codecs.names(header: Data()) == nil)
    }
}
