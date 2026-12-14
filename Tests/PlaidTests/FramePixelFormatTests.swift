import Testing
@testable import Plaid

@Suite("Pixel layout asked of libVLC for the display layer")
struct FramePixelFormatTests {
    @Test("Eight-bit pictures, hardware or software decoded, stay eight bits",
          arguments: ["CVPN", "I420", "NV12", "J420", "YV12", "I422", ""])
    func eightBits(chroma: String) {
        #expect(FramePixelFormat.matching(chroma: chroma) == .nv12)
    }

    @Test("Ten-bit and deeper pictures keep their depth",
          arguments: ["CVPP", "P010", "I0AL", "I0AB", "I2AL", "I4AL", "I0CL", "I0FL"])
    func tenBits(chroma: String) {
        #expect(FramePixelFormat.matching(chroma: chroma) == .p010)
    }

    @Test("PQ and HLG films are told apart from the file's transfer characteristics; the rest is standard range")
    func transfer() {
        #expect(FramePixelFormat.HDRTransfer(matroska: 16) == .pq)
        #expect(FramePixelFormat.HDRTransfer(matroska: 18) == .hlg)
        #expect(FramePixelFormat.HDRTransfer(matroska: 1) == nil)
        #expect(FramePixelFormat.HDRTransfer(matroska: 2) == nil)
    }

    @Test("The video track's transfer characteristics are read from the Matroska header")
    func transferInHeader() {
        let colour = MKV.element([0x55, 0xB0], MKV.element([0x55, 0xBA], MKV.number(16, bytes: 1)))
        let video = MKV.element([0xAE], MKV.element([0xD7], MKV.number(1, bytes: 1)) + MKV.element([0x83], MKV.number(1, bytes: 1))
            + MKV.element([0xE0], colour))
        var head = MatroskaHead()
        Matroska.read(MKV.element([0x16, 0x54, 0xAE, 0x6B], video), into: &head)
        #expect(head.videoTransfer == 16)
        Matroska.read(MKV.tracks, into: &head)
        #expect(head.videoTransfer == nil)
    }

    @Test("BGRA pictures are taken as they come", arguments: ["CVPB", "BGRA"])
    func bgra(chroma: String) {
        #expect(FramePixelFormat.matching(chroma: chroma) == .bgra)
        #expect(FramePixelFormat.bgra.planes == 1 && FramePixelFormat.nv12.planes == 2 && FramePixelFormat.p010.planes == 2)
    }

    @Test("Each layout carries libVLC's name for it")
    func names() {
        #expect(FramePixelFormat.bgra.chroma == "BGRA")
        #expect(FramePixelFormat.nv12.chroma == "NV12")
        #expect(FramePixelFormat.p010.chroma == "P010")
    }

    @Test("A padded picture is cropped to the film, which sits top left")
    func cropsPadding() {
        let crop = FramePixelFormat.crop(visibleWidth: 1920, visibleHeight: 1080, codedWidth: 1920, codedHeight: 1088)
        #expect(crop == .init(width: 1920, height: 1080, horizontalOffset: 0, verticalOffset: -4))
    }

    @Test("No crop when the picture is all film, or the film's size is unknown or too large")
    func noCrop() {
        #expect(FramePixelFormat.crop(visibleWidth: 1280, visibleHeight: 720, codedWidth: 1280, codedHeight: 720) == nil)
        #expect(FramePixelFormat.crop(visibleWidth: 0, visibleHeight: 0, codedWidth: 1920, codedHeight: 1088) == nil)
        #expect(FramePixelFormat.crop(visibleWidth: 3840, visibleHeight: 2160, codedWidth: 1920, codedHeight: 1088) == nil)
    }
}
