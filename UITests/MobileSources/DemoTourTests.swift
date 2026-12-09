import XCTest

/// A paced tour of the iPhone app for the product video, run on a simulator while `simctl io recordVideo` films it.
/// Signs in with a session token (Debug-only `-plaidDebugToken`), passed as `TEST_RUNNER_PLAID_DEMO_TOKEN`.
/// Each scene prints `TOUR|<Unix time>|<scene>`: the editor cuts on those marks. A scene whose screen is
/// missing (empty account, renamed label) is skipped, not failed: the tour films what is there.
final class DemoTourTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.h6245.plaid")
    private var start = Date()

    override func tearDown() {
        app.terminate()
    }

    func testProductTour() throws {
        let env = ProcessInfo.processInfo.environment
        let token = try XCTUnwrap(env["PLAID_DEMO_TOKEN"], "set TEST_RUNNER_PLAID_DEMO_TOKEN")
        app.launchArguments = ["-plaidDebugToken", token, "-plaidDebugEmail", env["PLAID_DEMO_EMAIL"] ?? "review@plaid-tv.app"]
        // Series followed for the release calendar, on this simulator only.
        app.launchEnvironment = ["PLAID_DEBUG_FOLLOW": env["PLAID_DEMO_FOLLOW"] ?? "tmdb:1416,tmdb:456,tmdb:4614"]
        start = Date()
        app.launch()

        let topOne = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Numéro 1'")).firstMatch
        guard topOne.waitForExistence(timeout: 40) else { return XCTFail("the home never loaded") }
        mark("home", hold: 4)
        slowScroll(times: 2)
        mark("home-rows", hold: 2)
        slowScroll(times: 2, up: false)

        // A film already out, so its page shows where to watch it.
        if let film = firstExisting(["Interstellar", "Dune", "Vice-versa", "Moon", "Solaris"], scrolling: 6) {
            film.tap()
            mark("title", hold: 4)
            slowScroll(times: 3)
            mark("title-where-to-watch", hold: 4)
            goBack()
        }

        if let saga = firstExisting(["Dune", "Star Wars", "Harry Potter", "La Terre du Milieu"], scrolling: 6) {
            saga.tap()
            mark("saga", hold: 4)
            if tapIfThere(app.buttons.matching(NSPredicate(format: "label CONTAINS 'histoire'")).firstMatch) { mark("saga-story-order", hold: 4) }
            goBack()
        }

        if tapIfThere(app.buttons["Ma liste"].firstMatch) {
            mark("my-list", hold: 3)
            if tapIfThere(app.buttons["Calendrier des sorties"].firstMatch) {
                mark("calendar", hold: 4)
                slowScroll(times: 2)
                mark("calendar-weeks", hold: 3)
                closeSheet()
            }
        }

        if tapIfThere(app.buttons["Recherche"].firstMatch) {
            let field = app.searchFields.firstMatch.exists ? app.searchFields.firstMatch : app.textFields.firstMatch
            if field.waitForExistence(timeout: 5) {
                field.tap()
                mark("search", hold: 1)
                for letter in "interstelar" { field.typeText(String(letter)); usleep(120_000) }
                mark("search-typo-corrected", hold: 5)
            }
        }

        if tapIfThere(app.buttons["Profils"].firstMatch) { mark("profiles", hold: 4) }
        if tapIfThere(app.buttons["Accueil"].firstMatch) { mark("end", hold: 3) }
    }

    // MARK: - Pacing

    private func mark(_ scene: String, hold seconds: Double) {
        print("TOUR|\(String(format: "%.2f", Date().timeIntervalSince1970))|\(scene)")
        usleep(UInt32(seconds * 1_000_000))
    }

    /// Calm scrolls a viewer can follow: a short drag, then a pause.
    private func slowScroll(times: Int, up: Bool = true) {
        let window = app.windows.firstMatch
        for _ in 0..<times {
            let from = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.75 : 0.35))
            let to = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: up ? 0.35 : 0.75))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: 600, thenHoldForDuration: 0.3)
            usleep(900_000)
        }
    }

    private func tapIfThere(_ element: XCUIElement, timeout: TimeInterval = 6) -> Bool {
        guard element.waitForExistence(timeout: timeout), onScreen(element) else { return false }
        element.tap()
        return true
    }

    /// Fully inside the window: `isHittable` throws for an element scrolled out of a lazy row.
    private func onScreen(_ element: XCUIElement) -> Bool {
        let frame = element.frame, window = app.windows.firstMatch.frame
        return !frame.isEmpty && window.contains(CGPoint(x: frame.midX, y: frame.midY))
    }

    private func firstExisting(_ labels: [String], scrolling: Int) -> XCUIElement? {
        for _ in 0...scrolling {
            if let hit = labels.lazy.map({ self.app.buttons[$0].firstMatch }).first(where: { $0.exists && self.onScreen($0) }) { return hit }
            slowScroll(times: 1)
        }
        return nil
    }

    private func goBack() {
        let back = app.navigationBars.buttons.element(boundBy: 0)
        if back.exists { back.tap() } else { app.swipeRight() }
        usleep(800_000)
    }

    private func closeSheet() {
        for label in ["OK", "Fermer", "Terminé"] where app.buttons[label].firstMatch.exists {
            app.buttons[label].firstMatch.tap()
            usleep(800_000)
            return
        }
        app.swipeDown(velocity: .slow)
        usleep(800_000)
    }
}
