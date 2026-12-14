import Foundation
import Testing
@testable import Plaid

struct PictureInPictureEligibilityTests {
    private let hevc4K = CastMedia(codec: .hevc, height: 2160)

    private func film(_ media: CastMedia?, duration: Double = 7200, subtitle: String? = nil) -> PictureInPictureEligibility.Film {
        .init(media: media, duration: duration, subtitleCodec: subtitle)
    }

    private func offered(_ film: PictureInPictureEligibility.Film, elsewhere: Bool = false, supported: Bool = true) -> Bool {
        PictureInPictureEligibility.isOffered(film, playsElsewhere: elsewhere, isSupported: supported)
    }

    @Test func h264AndHEVCFilmsWithTextOrNoSubtitlesAreOffered() {
        #expect(offered(film(hevc4K)))
        #expect(offered(film(CastMedia(codec: .h264, height: 1080), subtitle: "subt")))
        #expect(offered(film(hevc4K, subtitle: "ssa ")))
    }

    @Test func aPictureApplesPlayerCannotDecodeIsNotOffered() {
        for codec in [CastVideoCodec.vp9, .av1, .other] {
            #expect(!offered(film(CastMedia(codec: codec, height: 1080))))
        }
        #expect(!offered(film(CastMedia(codec: nil, height: nil))))
    }

    @Test func bitmapSubtitlesShownKeepTheFilmInTheApp() {
        #expect(!offered(film(hevc4K, subtitle: "pgs ")))
        #expect(!offered(film(hevc4K, subtitle: "spu ")))
        #expect(!offered(film(hevc4K, subtitle: "DVBS")))
    }

    @Test func soundThePhoneCannotConvertIsNotOffered() {
        #expect(!offered(film(CastMedia(codec: .hevc, height: 2160, hasConvertibleSound: false))))
    }

    @Test func nothingIsOfferedBeforeTheFilmIsKnownOrWhenItPlaysElsewhere() {
        #expect(!offered(film(nil)))
        #expect(!offered(film(hevc4K, duration: 0)))
        #expect(!offered(film(hevc4K), elsewhere: true))
        #expect(!offered(film(hevc4K), supported: false))
    }
}
