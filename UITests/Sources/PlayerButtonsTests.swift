import XCTest

/// The player's « Recommencer » and « Épisode suivant » with the remote, repeated to measure how reliable they are
/// (ADR 0074). Plays a local three-episode test series: serve a Matroska file with chapters « Opening » (5–25 s) and
/// « Ending » (270–300 s) of 300 s at `PLAID_TEST_EPISODE` (default http://127.0.0.1:8765/ep.mkv), with byte ranges.
/// Lines starting with `RELIABILITY|` sum up each check. Played without sound.
final class PlayerButtonsTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.h6245.plaid")
    private let remote = XCUIRemote.shared
    private static let episode = ProcessInfo.processInfo.environment["PLAID_TEST_EPISODE"] ?? "http://127.0.0.1:8765/ep.mkv"
    /// The controls hide after 5 s on the picture.
    private static let hidden: UInt32 = 7

    override func setUp() {
        continueAfterFailure = true
    }

    override func tearDown() {
        app.terminate()
    }

    /// Down from the picture lands on « Épisode suivant », never on « Recommencer ».
    func testDownFromThePictureLandsOnNextEpisode() {
        launch()
        var passed = 0
        for _ in 0..<8 {
            sleep(Self.hidden)
            remote.press(.down)
            if waitForFocus({ $0.hasPrefix("Épisode suivant") }) { passed += 1 } else { log("down", "focus on \(focusedLabel())") }
            remote.press(.up)
        }
        report("down-lands-on-next-episode", passed, of: 8)
    }

    /// Nothing pressed for 5 s hides the controls, a button focused or not; moving between buttons keeps them.
    func testControlsHideWithTheFocusOnAButton() {
        launch()
        sleep(Self.hidden)
        var passed = 0
        for _ in 0..<4 {
            remote.press(.down)
            guard waitForFocus({ $0.hasPrefix("Épisode suivant") }) else { log("idle", "no buttons: \(focusedLabel())"); continue }
            sleep(3)
            remote.press(.left)
            sleep(3)
            // 6 s after « down », 3 s after the last move: still there.
            guard app.buttons["Recommencer"].exists else { log("idle", "hidden while moving"); continue }
            let back = waitForFocus({ $0 == "Pause" }, timeout: 6)
            if back, !app.buttons["Recommencer"].exists { passed += 1 } else { log("idle", "focus on \(focusedLabel())") }
            // Once the controls have slid away: until then, down goes back to the button they left with.
            sleep(2)
        }
        report("controls-hide-from-a-button", passed, of: 4)
    }

    /// A scrub then a swipe down (the reflex « go to the buttons ») still reaches the buttons.
    func testDownRightAfterAScrubReachesTheButtons() {
        launch()
        var passed = 0
        for round in 0..<8 {
            sleep(Self.hidden)
            remote.press(round.isMultiple(of: 2) ? .right : .left)
            remote.press(round.isMultiple(of: 2) ? .right : .left)
            remote.press(.down)
            if waitForFocus({ $0.hasPrefix("Épisode suivant") }, timeout: 3) { passed += 1 } else { log("scrub-down", "focus on \(focusedLabel())") }
            remote.press(.up)
        }
        report("down-after-scrub-reaches-buttons", passed, of: 8)
    }

    /// « Recommencer » gives the focus to « Revenir à … », and a second click goes back to where the viewer was.
    func testRestartIsUndoneByASecondClick() {
        launch()
        sleep(12)
        var passed = 0
        for _ in 0..<4 {
            remote.press(.down)
            guard waitForFocus({ $0.hasPrefix("Épisode suivant") }) else { log("restart", "no buttons"); continue }
            for _ in 0..<4 where focusedLabel() != "Recommencer" { remote.press(.left) }
            remote.press(.select)
            guard waitForFocus({ $0.hasPrefix("Revenir à") }) else { log("restart", "focus on \(focusedLabel())"); continue }
            remote.press(.select)
            let undone = waitForFocus { $0 == "Pause" || $0 == "Lecture" }
                && !app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Revenir à'")).firstMatch.exists
            if undone { passed += 1 } else { log("undo", "focus on \(focusedLabel())") }
            sleep(Self.hidden + 5)
        }
        report("restart-undone-by-second-click", passed, of: 4)
    }

    /// « Épisode suivant » opens S1:É2, and on É2 it is gone: É3 is not aired yet.
    func testNextEpisodeOpensTheNextAndSkipsAnUnairedOne() {
        launch()
        sleep(Self.hidden)
        remote.press(.down)
        XCTAssertTrue(waitForFocus { $0.hasPrefix("Épisode suivant, saison 1, épisode 2") })
        remote.press(.select)
        let opened = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'S1:É2'")).firstMatch.waitForExistence(timeout: 20)
        XCTAssertTrue(opened, "S1:É2 did not open")
        XCTAssertTrue(waitForFocus({ $0 == "Pause" || $0 == "Lecture" }, timeout: 15), "focus did not come back to the picture")
        sleep(Self.hidden)
        remote.press(.down)
        let noNext = waitForFocus { $0 == "Audio" || $0 == "Recommencer" }
        XCTAssertTrue(noNext, "on É2 down went to \(focusedLabel())")
        report("next-episode-chain", opened && noNext ? 1 : 0, of: 1)
    }

    /// Over the credits the card takes the focus, fills, and opens the next episode by itself.
    func testCreditsCardTakesTheFocusAndPlaysOn() {
        launch(startAt: 262)
        let card = waitForFocus({ $0.hasPrefix("Épisode suivant, saison 1, épisode 2") }, timeout: 20)
        XCTAssertTrue(card, "card focus: \(focusedLabel())")
        let opened = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'S1:É2'")).firstMatch.waitForExistence(timeout: 30)
        XCTAssertTrue(opened, "S1:É2 did not start by itself")
        report("credits-card-autoplay", card && opened ? 1 : 0, of: 1)
    }

    /// « Regarder le générique » dismisses the card and the credits play on.
    func testWatchCreditsKeepsTheEpisode() {
        launch(startAt: 262)
        guard waitForFocus({ $0.hasPrefix("Épisode suivant, saison 1, épisode 2") }, timeout: 20) else {
            return XCTFail("no card: \(focusedLabel())")
        }
        remote.press(.left)
        XCTAssertTrue(waitForFocus { $0 == "Regarder le générique" })
        remote.press(.select)
        let back = waitForFocus { $0 == "Pause" || $0 == "Lecture" }
        sleep(12)
        let stayed = !app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'S1:É2'")).firstMatch.exists
        XCTAssertTrue(back && stayed)
        report("watch-credits-keeps-episode", back && stayed ? 1 : 0, of: 1)
    }

    // MARK: - Helpers

    private func launch(startAt: Int? = nil) {
        app.launchArguments = ["-plaidDebugPlayEpisodes", Self.episode] + (startAt.map { ["-plaidDebugStartAt", "\($0)"] } ?? [])
        // No sound: the simulator's CoreAudio deadlocked after many launches and aborted the app (« RPC timeout »).
        app.launchEnvironment = ["PLAID_DEBUG_MEDIA_OPTIONS": ":no-audio"]
        app.launch()
        XCTAssertTrue(waitForFocus({ $0 == "Pause" || $0 == "Lecture" }, timeout: 30), "the player did not open")
    }

    private func focusedLabel() -> String {
        let element = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        guard element.exists else { return "-" }
        return element.label.isEmpty ? element.identifier : element.label
    }

    private func waitForFocus(_ matches: (String) -> Bool, timeout: TimeInterval = 2) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if matches(focusedLabel()) { return true }
            usleep(200_000)
        } while Date() < end
        return false
    }

    private func report(_ name: String, _ passed: Int, of total: Int) {
        print("RELIABILITY|\(name)|\(passed)/\(total)")
        XCTAssertEqual(passed, total, name)
    }

    private func log(_ check: String, _ text: String) {
        print("RELIABILITY-MISS|\(check)|\(text)")
    }
}

/// Leaving a title resumed from the home lands on its page, then on the card that was pressed (ADR 0099). Needs
/// `python3 scripts/resume-test-server.py <silent 300 s .mkv>` and the network (the home's rows come from TMDB).
/// Signs the app in for good: uninstall it and run `xcrun simctl keychain <udid> reset` before `PlayerButtonsTests`,
/// or the refused token closes their player.
final class ResumeReturnTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.h6245.plaid")
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
        app.launchArguments = ["-plaid.apiBaseURL", "http://localhost:8765", "-plaidDebugToken", "t",
                               "-plaidDebugEmail", "test@example.com"]
        app.launchEnvironment = ["PLAID_DEBUG_MEDIA_OPTIONS": ":no-audio"]
        app.launch()
    }

    override func tearDown() { app.terminate() }

    func testBackFromAResumedSeriesShowsItsPageThenTheHome() {
        resumeThenLeave(card: "Breaking Bad", playTitle: "Reprendre S1:É2")
    }

    func testBackFromAResumedFilmShowsItsPageThenTheHome() {
        resumeThenLeave(card: "Interstellar", playTitle: "Reprendre")
    }

    private func resumeThenLeave(card: String, playTitle: String) {
        // A first sign-in asks who is watching.
        if waitForFocus(timeout: 12, { $0.contains("Test") }) { remote.press(.select) }
        XCTAssertTrue(app.staticTexts["Reprendre la lecture"].waitForExistence(timeout: 40), "no resume row")
        for _ in 0..<6 where !focusedLabel().contains(card) {
            // The last title played comes first: the other one is on its right.
            let onResumeRow = focusedLabel().contains("Breaking Bad") || focusedLabel().contains("Interstellar")
            remote.press(onResumeRow ? .right : .down)
            usleep(700_000)
        }
        XCTAssertTrue(focusedLabel().contains(card), "focus on \(focusedLabel())")
        let pressed = focusedLabel()
        remote.press(.select)
        XCTAssertTrue(waitForFocus(timeout: 40) { $0 == "Pause" }, "player did not open: \(focusedLabel())")
        sleep(7) // the controls are hidden: one Menu closes the player
        attach("player")
        remote.press(.menu)
        XCTAssertTrue(waitForFocus(timeout: 8) { $0 == playTitle }, "after the player: \(focusedLabel())")
        attach("title page")
        remote.press(.menu)
        XCTAssertTrue(waitForFocus(timeout: 8) { $0.contains(card) && $0 != playTitle }, "after the page: \(focusedLabel())")
        attach("home")
        print("RELIABILITY|resume-return-\(card)|1/1|\(pressed)")
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func focusedLabel() -> String {
        let element = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        return element.exists ? element.label : "-"
    }

    private func waitForFocus(timeout: TimeInterval, _ matches: (String) -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        repeat {
            if matches(focusedLabel()) { return true }
            usleep(300_000)
        } while Date() < end
        return false
    }
}
