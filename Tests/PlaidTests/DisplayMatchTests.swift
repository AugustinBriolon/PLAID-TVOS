import Foundation
import TVVLCKit
import Testing
@testable import Plaid

struct DisplayMatchTests {
    @Test func libVLCRatesBecomeFilmRates() {
        let info: [Any] = [
            [VLCMediaTracksInformationType: VLCMediaTracksInformationTypeAudio],
            [VLCMediaTracksInformationType: VLCMediaTracksInformationTypeVideo,
             VLCMediaTracksInformationFrameRate: NSNumber(value: 24000), VLCMediaTracksInformationFrameRateDenominator: NSNumber(value: 1001)],
        ]
        let rate = VLCPlayerEngine.frameRate(from: info)
        #expect(rate.map { abs($0 - 23.976) < 0.001 } == true)
        #expect(VLCPlayerEngine.frameRate(from: [[VLCMediaTracksInformationType: VLCMediaTracksInformationTypeVideo]]) == nil)
        #expect(VLCPlayerEngine.frameRate(from: nil) == nil)
    }

    @Test func onlyPlausibleRatesAreRequested() {
        #expect(DisplayMatch.refreshRate(for: 25) == 25)
        #expect(DisplayMatch.refreshRate(for: 0) == nil)
        #expect(DisplayMatch.refreshRate(for: 1000) == nil)
        #expect(DisplayMatch.refreshRate(for: nil) == nil)
    }
}
