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

    @Test func theCardFillsOnWhatIsWatchedAfterItAppears() {
        #expect(UpNext.progress(playedSinceShown: 0) == 0)
        #expect(UpNext.progress(playedSinceShown: 5) == 0.5)
        #expect(UpNext.progress(playedSinceShown: 10) == 1)
        #expect(UpNext.progress(playedSinceShown: 40) == 1)
        #expect(UpNext.progress(playedSinceShown: -3) == 0)
    }

    @Test func theCreditsCountAsTheEndWhenSaving() {
        // 2 min 32 left of a 24 min episode is under the 90 % threshold: in the credits it still saves as finished.
        #expect(UpNext.savedPosition(currentTime: 1288, duration: 1440, creditsStart: 1280) == 1440)
        #expect(UpNext.savedPosition(currentTime: 1200, duration: 1440, creditsStart: 1280) == 1200)
    }

    @Test func theOpeningRunsUntilTheNextChapter() {
        let chapters = [UpNext.Chapter(name: "Prologue", start: 0), UpNext.Chapter(name: "Opening", start: 95),
                        UpNext.Chapter(name: "Partie A", start: 185), UpNext.Chapter(name: "Ending", start: 1290)]
        #expect(UpNext.opening(duration: 1420, chapters: chapters) == 95..<185)
        #expect(UpNext.opening(duration: 1420, chapters: [UpNext.Chapter(name: "OP", start: 0), UpNext.Chapter(name: "A", start: 90)]) == 0..<90)
        // No chapter after it, too long to be a title sequence, or none at all: nothing to skip.
        #expect(UpNext.opening(duration: 1420, chapters: [UpNext.Chapter(name: "Opening", start: 0)]) == nil)
        #expect(UpNext.opening(duration: 1420, chapters: [UpNext.Chapter(name: "Intro", start: 0), UpNext.Chapter(name: "A", start: 600)]) == nil)
        #expect(UpNext.opening(duration: 1420, chapters: []) == nil)
    }
}
