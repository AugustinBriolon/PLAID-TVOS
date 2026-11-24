import Foundation
import Testing
@testable import Plaid

struct UpNextTests {
    @Test func creditsStartAtANamedChapterInTheSecondHalf() {
        let chapters = [UpNext.Chapter(name: "Opening", start: 60), UpNext.Chapter(name: "Partie A", start: 150),
                        UpNext.Chapter(name: "Ending", start: 1290), UpNext.Chapter(name: "Preview", start: 1380)]
        #expect(UpNext.creditsStart(duration: 1420, chapters: chapters) == 1290)
        #expect(UpNext.creditsStart(duration: 1420, chapters: [UpNext.Chapter(name: "Générique de fin", start: 1300)]) == 1300)
        #expect(UpNext.creditsStart(duration: 1420, chapters: [UpNext.Chapter(name: "ED", start: 1310)]) == 1310)
    }

    @Test func withoutACreditsChapterTheCardComesAMinuteBeforeTheEnd() {
        #expect(UpNext.creditsStart(duration: 1420, chapters: []) == 1360)
        // « Credits » in the first half is an opening sequence, and « Edge » is not « ED ».
        let early = [UpNext.Chapter(name: "Credits", start: 30), UpNext.Chapter(name: "Edge of night", start: 1000)]
        #expect(UpNext.creditsStart(duration: 1420, chapters: early) == 1360)
    }

    @Test func theCardFillsInTenSecondsOfPlayback() {
        #expect(UpNext.progress(currentTime: 1289, duration: 1420, creditsStart: 1290) == nil)
        #expect(UpNext.progress(currentTime: 1290, duration: 1420, creditsStart: 1290) == 0)
        #expect(UpNext.progress(currentTime: 1295, duration: 1420, creditsStart: 1290) == 0.5)
        #expect(UpNext.progress(currentTime: 1310, duration: 1420, creditsStart: 1290) == 1)
        // Credits shorter than the countdown fill by the end of the file.
        #expect(UpNext.progress(currentTime: 1418, duration: 1420, creditsStart: 1416) == 0.5)
        #expect(UpNext.progress(currentTime: 10, duration: 0, creditsStart: 0) == nil)
    }
}
