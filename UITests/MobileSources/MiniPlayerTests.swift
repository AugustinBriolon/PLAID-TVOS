import XCTest

/// The player reduced to the bar above the tabs (ADR 0060, amendment of 2026-12-18), on a simulator.
///
/// Before running: the app installed from the main project (PlaidMobile scheme, Debug) and a silent film copied into
/// its Documents as `cast-check.mkv` (`scripts/cast-sim/check.sh` does both). `TEST_RUNNER_PLAID_TEST_FILM` is the
/// film's `file://` address, for the test series. The cast test needs `scripts/cast-sim/cast-sim.mjs --name "Plaid Sim"`
/// running, and is skipped without `TEST_RUNNER_PLAID_TEST_CAST=1`.
final class MiniPlayerTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.h6245.plaid")
    private var reduce: XCUIElement { app.buttons["Réduire le lecteur"].firstMatch }
    private var close: XCUIElement { app.buttons["Fermer"].firstMatch }
    private var barPause: XCUIElement { app.buttons["Pause"].firstMatch }
    private var barPlay: XCUIElement { app.buttons["Lecture"].firstMatch }

    override func setUp() { continueAfterFailure = false }

    override func tearDown() {
        app.terminate() // never leave the film playing
    }

    func testAFilmOnThePhoneReducesAndComesBack() {
        app.launchEnvironment = ["PLAID_DEBUG_PLAY_URL": "documents:cast-check.mkv"]
        app.launch()
        let before = reduceWithTheButton()

        // The bar drives the film.
        barPause.tap()
        XCTAssertTrue(barPlay.waitForExistence(timeout: 5), "the bar's button did not turn to « Lecture » after a pause")
        barPlay.tap()
        XCTAssertTrue(barPause.waitForExistence(timeout: 5), "the bar's button did not turn to « Pause » after a play")

        // It follows the viewer from tab to tab.
        app.tabBars.buttons["Films"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Film de test"].firstMatch.waitForExistence(timeout: 5), "no bar on another tab")

        // Leaving the app and coming back keeps it, and the film.
        XCUIDevice.shared.press(.home)
        sleep(4)
        app.activate()
        XCTAssertTrue(barPause.waitForExistence(timeout: 10), "the film did not play on after a trip to the home screen")

        // A tap opens the player again, further in the film than it was left.
        mark("tap bar")
        app.staticTexts["Film de test"].firstMatch.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5), "a tap on the bar did not open the player")
        showControls()
        XCTAssertGreaterThan(clock(), before + 5, "the film did not play while reduced")

        // A swipe down reduces it again.
        mark("swipe down")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5), "a swipe down did not reduce the player")
        XCTAssertTrue(barPause.waitForExistence(timeout: 5), "no bar after a swipe down")

        // Closing the player ends the film and takes the bar away.
        app.staticTexts["Film de test"].firstMatch.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        showControls()
        close.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
        sleep(2)
        XCTAssertFalse(app.staticTexts["Film de test"].exists, "the bar stayed after the player was closed")
        XCTAssertFalse(barPause.exists)
    }

    func testAnotherFilmAsksBeforeItReplacesTheReducedOne() {
        app.launchEnvironment = ["PLAID_DEBUG_PLAY_URL": "documents:cast-check.mkv", "PLAID_DEBUG_PLAY_SECOND": "25,45"]
        app.launch()
        reduceWithTheButton()
        let alert = app.alerts["Remplacer la lecture en cours ?"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 30), "no question before another film replaced the reduced one")
        alert.buttons["Annuler"].tap()
        sleep(2)
        XCTAssertTrue(app.staticTexts["Film de test"].firstMatch.exists, "the reduced film went away after « Annuler »")
        XCTAssertTrue(barPause.exists, "the reduced film stopped after « Annuler »")
        XCTAssertFalse(close.exists)

        XCTAssertTrue(alert.waitForExistence(timeout: 30), "no second question")
        alert.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Lire'")).firstMatch.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 10), "the other film's player did not open")
        XCTAssertTrue(app.staticTexts["Autre film"].firstMatch.waitForExistence(timeout: 10), "the player does not show the other film")
    }

    /// The tip sits in the page: it must show, and must not take the tap meant for the player.
    func testTheTipShowsAndLeavesThePlayerUsable() {
        app.launchEnvironment = ["PLAID_DEBUG_PLAY_URL": "documents:cast-check.mkv", "PLAID_DEBUG_RESET_TIPS": "1"]
        app.launch()
        XCTAssertTrue(reduce.waitForExistence(timeout: 30))
        let tip = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'par-dessus les autres apps'")).firstMatch
        // The tip lives with the controls, which hide after 5 s of playback: they are brought back until it is seen.
        for _ in 0..<4 where !tip.exists {
            showControls()
            _ = tip.waitForExistence(timeout: 4)
        }
        XCTAssertTrue(tip.exists, "the tip on the reduce button does not show")
        showControls()
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.lifetime = .keepAlways
        add(shot)
        // One tap, with the tip up: the player reduces at once.
        reduce.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5), "the tap went to the tip, not to the button")
    }

    func testTheNextEpisodeStartsWhileReduced() throws {
        guard let film = ProcessInfo.processInfo.environment["PLAID_TEST_FILM"] else { throw XCTSkip("PLAID_TEST_FILM not set") }
        // The test film lasts 180 s: started near its end, the next episode follows by itself.
        app.launchEnvironment = ["PLAID_DEBUG_PLAY_EPISODES": film, "PLAID_DEBUG_START_AT": "150"]
        app.launch()
        reduceWithTheButton()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Le début'")).firstMatch.waitForExistence(timeout: 5),
                      "the bar does not name the episode: \(app.debugDescription.suffix(1500))")
        let next = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'La suite'")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 90), "the next episode did not start while the player was reduced")
        XCTAssertFalse(close.exists, "the player opened by itself for the next episode")
        XCTAssertTrue(barPause.waitForExistence(timeout: 30), "the next episode does not play")
    }

    func testACastReducesAndIsDrivenFromTheBar() throws {
        guard ProcessInfo.processInfo.environment["PLAID_TEST_CAST"] != nil else { throw XCTSkip("PLAID_TEST_CAST not set") }
        app.launchEnvironment = ["PLAID_DEBUG_PLAY_URL": "documents:cast-check.mkv"]
        app.launch()
        XCTAssertTrue(reduce.waitForExistence(timeout: 30))
        sleep(5) // the film's length is known: the TV gets the whole-film stream
        showControls()
        app.buttons["Lire sur"].firstMatch.tap()
        let tv = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Plaid Sim'")).firstMatch
        XCTAssertTrue(tv.waitForExistence(timeout: 20), "the simulated Chromecast is not listed")
        tv.tap()
        let onTV = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Lecture sur'")).firstMatch
        XCTAssertTrue(onTV.waitForExistence(timeout: 30), "the film did not go to the TV")
        sleep(12) // the TV loads and starts by itself
        reduceWithTheButton()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Sur Plaid Sim'")).firstMatch.exists,
                      "the bar does not name the TV")
        mark("bar: PAUSE")
        barPause.tap()
        XCTAssertTrue(barPlay.waitForExistence(timeout: 5))
        sleep(4)
        mark("bar: PLAY")
        barPlay.tap()
        XCTAssertTrue(barPause.waitForExistence(timeout: 5))
        sleep(4)

        // Out of the app: the TV plays on, and no Picture in Picture window opens for a cast.
        mark("home screen")
        XCUIDevice.shared.press(.home)
        sleep(8)
        app.activate()
        XCTAssertTrue(barPause.waitForExistence(timeout: 10), "the cast did not survive a trip to the home screen")

        // Back on the phone: the player opens by itself, the picture is here again.
        app.staticTexts["Film de test"].firstMatch.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        showControls()
        app.buttons["Lire sur"].firstMatch.tap()
        let phone = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Cet iPhone'")).firstMatch
        XCTAssertTrue(phone.waitForExistence(timeout: 10))
        mark("back to the phone")
        phone.tap()
        sleep(6)
        showControls()
        close.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5))
    }

    /// Returns the film's second when it was reduced.
    @discardableResult
    private func reduceWithTheButton() -> Int {
        if !reduce.waitForExistence(timeout: 30) { showControls() }
        XCTAssertTrue(reduce.exists, "the player did not open")
        showControls()
        let second = clock()
        mark("tap reduce")
        reduce.tap()
        XCTAssertTrue(app.tabBars.firstMatch.waitForExistence(timeout: 5), "the player did not reduce")
        XCTAssertTrue(app.staticTexts["Film de test"].firstMatch.waitForExistence(timeout: 5)
                      || app.staticTexts["Série de test"].firstMatch.waitForExistence(timeout: 1), "no bar above the tabs")
        XCTAssertFalse(close.exists, "the player is still on screen")
        return second
    }

    /// The controls hide on the picture after a few seconds: a tap in the middle brings them back.
    private func showControls() {
        for attempt in 0..<4 where !(reduce.exists && reduce.isHittable) {
            print("MINIPLAYER|controls not reachable (\(attempt)): buttons \(app.buttons.allElementsBoundByIndex.map(\.label))")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).tap()
            _ = reduce.waitForExistence(timeout: 2)
        }
    }

    /// The film's second on the player's clock; 0 when the player is not on screen.
    private func clock() -> Int {
        let shown = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", #"^\d+:\d\d$"#)).firstMatch
        guard shown.exists else { return 0 }
        let parts = shown.label.split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : 0
    }

    private func mark(_ text: String) {
        print("MINIPLAYER|\(Date().formatted(date: .omitted, time: .standard))|\(text)")
    }
}
