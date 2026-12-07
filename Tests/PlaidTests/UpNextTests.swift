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
        #expect(UpNext.creditsStart(duration: 1420, chapters: early) == 1360)        // A file shorter than two minutes is not seen from its first second.
        #expect(UpNext.creditsStart(duration: 62, chapters: []) == 31)
    }

    @Test func creditsRunningToTheEndShowTheCardAtTheChapterAndFillOnWhatIsWatched() {
        let anime = [UpNext.Chapter(name: "Partie A", start: 0), UpNext.Chapter(name: "Ending", start: 1290),
                     UpNext.Chapter(name: "Preview", start: 1380)]
        let plan = UpNext.plan(duration: 1420, chapters: anime)
        #expect(plan == UpNext.Plan(cardAt: 1290, creditsRunToEnd: true))
        // Jumped to 1400: the card still fills over the ten seconds watched from then on, and a pause holds it.
        #expect(UpNext.progress(plan: plan, playedSinceShown: 0, currentTime: 1400, duration: 1420) == 0)
        #expect(UpNext.progress(plan: plan, playedSinceShown: 5, currentTime: 1300, duration: 1420) == 0.5)
        #expect(UpNext.progress(plan: plan, playedSinceShown: 40, currentTime: 1330, duration: 1420) == 1)
        #expect(UpNext.progress(plan: plan, playedSinceShown: -3, currentTime: 1290, duration: 1420) == 0)
    }

    @Test func aGuessNeverStartsTheNextEpisodeBeforeTheEnd() {
        // No chapters: the card shows 30 s before the end and fills over the last 10 s only.
        let guess = UpNext.plan(duration: 1420, chapters: [])
        #expect(guess == UpNext.Plan(cardAt: 1390, creditsRunToEnd: false))
        #expect(UpNext.progress(plan: guess, playedSinceShown: 25, currentTime: 1405, duration: 1420) == 0)
        #expect(UpNext.progress(plan: guess, playedSinceShown: 25, currentTime: 1415, duration: 1420) == 0.5)
        #expect(UpNext.progress(plan: guess, playedSinceShown: 30, currentTime: 1420, duration: 1420) == 1)
        // A scene after the credits (not a preview) is story: same rule, the credits do not start the countdown.
        let stinger = [UpNext.Chapter(name: "Credits", start: 5200), UpNext.Chapter(name: "Post-credits", start: 5500)]
        #expect(UpNext.plan(duration: 5600, chapters: stinger) == UpNext.Plan(cardAt: 5570, creditsRunToEnd: false))
        let epilogue = [UpNext.Chapter(name: "Ending", start: 1290), UpNext.Chapter(name: "Épilogue", start: 1380)]
        #expect(UpNext.plan(duration: 1420, chapters: epilogue) == UpNext.Plan(cardAt: 1390, creditsRunToEnd: false))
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

struct UpNextCountdownTests {
    @Test func aLongerCountdownFillsSlowerAndBringsAGuessedCardEarlier() {
        let guess = UpNext.plan(duration: 1420, chapters: [], countdown: 30)
        #expect(guess == UpNext.Plan(cardAt: 1390, creditsRunToEnd: false))
        #expect(UpNext.plan(duration: 1420, chapters: [], countdown: 45).cardAt == 1375)
        #expect(UpNext.progress(plan: guess, playedSinceShown: 0, currentTime: 1405, duration: 1420, countdown: 30) == 0.5)
        let anime = [UpNext.Chapter(name: "Ending", start: 1290)]
        let credits = UpNext.plan(duration: 1420, chapters: anime, countdown: 20)
        #expect(UpNext.progress(plan: credits, playedSinceShown: 5, currentTime: 1295, duration: 1420, countdown: 20) == 0.25)
    }

    @Test func aCountdownOfZeroNeverStartsTheNextEpisode() {
        let plan = UpNext.plan(duration: 1420, chapters: [UpNext.Chapter(name: "Ending", start: 1290)], countdown: 0)
        #expect(UpNext.progress(plan: plan, playedSinceShown: 500, currentTime: 1420, duration: 1420, countdown: 0) == 0)
        #expect(UpNext.countdownValue(0, countdown: 0).isEmpty)
        #expect(UpNext.countdownValue(0.5, countdown: 20) == "Lancement automatique dans 10 secondes")
        #expect(0.countdownTitle == "Désactivé" && 15.countdownTitle == "15 s")
    }

    @Test func nextEpisodeButtonsNameTheEpisode() {
        let next = VideoItem(id: "x", name: "Le retour", season: 2, number: 5)
        #expect(UpNext.nextTitle(next) == "Épisode suivant · S2:É5")
        #expect(UpNext.nextAccessibilityLabel(next) == "Épisode suivant, saison 2, épisode 5 : Le retour")
        #expect(UpNext.nextAccessibilityLabel(VideoItem(id: "y", season: 1, number: 1)) == "Épisode suivant, saison 1, épisode 1")
    }

    @Test func restartCanBeUndoneForAFewSecondsOnly() {
        #expect(PlayerController.restartUndoPosition(from: 1394, playedSinceRestart: 0) == 1394)
        #expect(PlayerController.restartUndoPosition(from: 1394, playedSinceRestart: 7.9) == 1394)
        #expect(PlayerController.restartUndoPosition(from: 1394, playedSinceRestart: 8) == nil)
        // Near the start there is nothing to go back to; after an undo or a new episode, nothing either.
        #expect(PlayerController.restartUndoPosition(from: 4, playedSinceRestart: 0) == nil)
        #expect(PlayerController.restartUndoPosition(from: nil, playedSinceRestart: 0) == nil)
    }
}
