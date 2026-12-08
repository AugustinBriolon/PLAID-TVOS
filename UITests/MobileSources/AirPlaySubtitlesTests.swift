import XCTest

/// Subtitles over AirPlay video (ADR 0060), driven on a real iPhone while a person watches the TV.
///
/// Before running: the app installed from the main project (PlaidMobile scheme), the AirPlay route already set to the
/// TV (Control Center), and a Matroska film with two text subtitle tracks in French and English (the sheet labels rows by language)
/// copied into the app's Documents:
///   xcrun devicectl device copy to --device <UDID> --domain-type appDataContainer \
///     --domain-identifier com.h6245.plaid --source subs.mkv --destination Documents/subs.mkv
/// `TEST_RUNNER_PLAID_TEST_FILM=documents:other.mkv` plays another file. Each step prints a line starting with
/// `AIRPLAYSUBS|` and the time, for the watcher to say what the TV showed then; the cast report sent when the player
/// closes lists what the TV asked for.
final class AirPlaySubtitlesTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.h6245.plaid")
    private static let film = ProcessInfo.processInfo.environment["PLAID_TEST_FILM"] ?? "documents:subs.mkv"

    override func tearDown() {
        app.terminate() // never leave the film playing on the TV
    }

    func testSubtitlesFollowTheChosenTrackOnTheTV() {
        app.launchEnvironment = ["PLAID_DEBUG_PLAY_URL": Self.film]
        app.launch()
        let onTV = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Lecture sur'")).firstMatch
        XCTAssertTrue(onTV.waitForExistence(timeout: 60), "the picture did not go to the TV: is AirPlay set to it?")
        step("picture on the TV: no subtitles expected", hold: 15)

        choose("Français")
        step("French subtitles expected (« Sous-titre FR m:ss », matching the clock in the picture)", hold: 30)

        choose("Anglais")
        step("English subtitles expected (« Subtitle EN m:ss »)", hold: 30)

        choose("Désactivés")
        step("no subtitles expected", hold: 15)

        showControls()
        app.buttons["Fermer"].firstMatch.tap()
        step("player closed: the cast report is sent now", hold: 3)
    }

    /// Opens « Audio et sous-titres », picks the row labelled `track` (a language, or « Désactivés »), closes the sheet.
    private func choose(_ track: String) {
        showControls()
        app.buttons["Audio et sous-titres"].firstMatch.tap()
        let row = app.buttons[track].firstMatch
        guard row.waitForExistence(timeout: 10) else {
            return XCTFail("no subtitle row « \(track) »; buttons: \(app.buttons.allElementsBoundByIndex.map(\.label))")
        }
        row.tap()
        let done = app.buttons["OK"].firstMatch
        if done.waitForExistence(timeout: 3) { done.tap() }
    }

    /// The controls hide on the picture after a few seconds: a tap in the middle brings them back.
    private func showControls() {
        let tracks = app.buttons["Audio et sous-titres"].firstMatch
        if tracks.exists && tracks.isHittable { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        _ = tracks.waitForExistence(timeout: 3)
    }

    private func step(_ text: String, hold seconds: UInt32) {
        print("AIRPLAYSUBS|\(Date().formatted(date: .omitted, time: .standard))|\(text)")
        sleep(seconds)
    }
}
