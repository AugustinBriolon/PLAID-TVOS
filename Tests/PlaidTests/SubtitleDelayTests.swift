import Foundation
import Testing
@testable import Plaid

struct SubtitleDelayTests {
    @Test func pressesMoveByAQuarterSecondWithoutDrift() {
        var delay = 0.0
        for _ in 0..<7 { delay = SubtitleDelay.moved(delay, by: 1) }
        #expect(delay == 1.75)
        #expect(SubtitleDelay.moved(1.75, by: -8) == -0.25)
        #expect(SubtitleDelay.moved(0.1, by: 0) == 0)
    }

    @Test func theOffsetStaysWithinThirtySeconds() {
        #expect(SubtitleDelay.moved(29.9, by: 4) == 30)
        #expect(SubtitleDelay.moved(-30, by: -1) == -30)
    }

    @Test func labelsAndLibVLCUnits() {
        #expect(SubtitleDelay.title(0) == "0 s")
        #expect(SubtitleDelay.title(0.5) == "+0,50 s")
        #expect(SubtitleDelay.title(-1.25) == "−1,25 s")
        #expect(SubtitleDelay.spokenValue(-1.25) == "1,25 secondes plus tôt")
        #expect(SubtitleDelay.spokenValue(0) == "Synchronisés")
        #expect(SubtitleDelay.microseconds(-0.25) == -250_000)
    }
}
