import XCTest

/// Drives the installed app with the remote and reports every arrow press the focus did not follow (ADR 0032).
/// Lines starting with `AUDIT|` in the test output are the result. Nothing destructive is ever selected.
final class FocusAuditRoutes: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.h6245.plaid")
    private let remote = XCUIRemote.shared
    private var route = ""
    private var step = 0
    /// Off while walking a page for reachability: explaining each edge reads every control, seconds per press.
    private var explainsEdges = true

    private struct Focus: Equatable {
        let label: String
        let frame: CGRect
        var text: String { "\(label) [\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))]" }
    }

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: - Routes

    func testRoute1Settings() {
        launch("settings", route: "reglages")
        sweep(.up, 6)
        for _ in 0..<5 {
            press(.right)
            sweep(.down, 6)
            sweep(.up, 6)
            // Back to the sidebar from wherever the page left the focus (a row can hold several buttons),
            // without overshooting into the rail.
            for _ in 0..<4 where !(focus().map { Self.sidebarTitles.contains(where: $0.label.hasPrefix) } ?? false) {
                press(.left)
            }
            press(.down)
        }
    }

    func testRoute2Profiles() {
        launch("profiles", route: "profils")
        // From every card: down must reach the buttons, up must come back.
        for _ in 0..<6 {
            press(.down)
            press(.up)
            press(.right)
        }
        sweep(.down, 2)
        sweep(.left, 3)
        sweep(.right, 3)
        sweep(.up, 2)
        openEditorIfSafe()
    }

    func testRoute3Search() {
        launch("search", route: "recherche")
        sweep(.down, 6)
        sweep(.right, 5)
        sweep(.left, 5)
        sweep(.up, 6)
        sweep(.right, 8)
        sweep(.down, 3)
        sweep(.left, 8)
    }

    func testRoute4Player() {
        launch(nil, route: "lecteur", extra: ["-plaidDebugPlayURL", Self.demoFilm])
        sleep(20)
        if app.alerts.count > 0 || app.buttons["OK"].exists {
            log("SKIPPED", "no playable source for the demo film on this account")
            remote.press(.select)
            return
        }
        shot("lecteur-start")
        press(.down)
        sweep(.right, 3)
        sweep(.left, 3)
        guard select(whenFocusIs: "Audio") else { return }
        sleep(1)
        shot("lecteur-panel")
        sweep(.down, 4)
        sweep(.up, 4)
        press(.right)
        sweep(.down, 4)
        sweep(.up, 4)
        press(.left)
        remote.press(.menu)
        sleep(1)
        press(.up)
        press(.down)
        for _ in 0..<3 where app.state == .runningForeground { remote.press(.menu); sleep(1) }
    }

    /// Freely licensed files with several tracks: the Matroska test file (2 audio, 8 subtitles) and Sintel
    /// (1 audio, 10 subtitles). Paused first: the script is slower than the panel's idle timeout, and the first file
    /// lasts 46 s. Played as bare links: nothing reaches the profile's history.
    func testRoute4bPlayerTracks() {
        walkTrackPanels(route: "pistes-audio", link: "https://github.com/ietf-wg-cellar/matroska-test-files/raw/master/test_files/test5.mkv", pauseFirst: true)
        walkTrackPanels(route: "pistes-sous-titres", link: "https://download.blender.org/durian/movies/Sintel.2010.1080p.mkv", pauseFirst: true)
    }

    private func walkTrackPanels(route: String, link: String, pauseFirst: Bool) {
        launch(nil, route: route, extra: ["-plaidDebugPlayURL", link])
        sleep(14)
        if app.alerts.count > 0 || app.buttons["OK"].exists {
            log("SKIPPED", "the test film did not play")
            remote.press(.select)
            return
        }
        if pauseFirst {
            // The video surface reads « Pause » to VoiceOver while playing (ADR 0034).
            guard select(whenFocusIs: "Pause") else { return }
            sleep(1)
        }
        press(.down)
        press(.right)
        press(.left)
        guard select(whenFocusIs: "Audio") else { return }
        sleep(2)
        shot("\(route)-panel")
        log("PANEL", "opened on \(focus()?.text ?? "-")")
        sweep(.down, 4)
        sweep(.up, 4)
        press(.right)
        sweep(.down, 11)
        sweep(.up, 11)
        press(.left)
        // Pick another audio track, then come back to the controls.
        press(.down)
        guard app.buttons["Audio"].exists else { return log("SKIPPED", "the player closed: nothing selected") }
        remote.press(.select)
        sleep(2)
        shot("\(route)-after-choice")
        log("CHOICE", "focus after choosing a track: \(focus()?.text ?? "-")")
        remote.press(.menu)
        sleep(1)
        log("CLOSED", "focus after Menu: \(focus()?.text ?? "-")")
        press(.right)
        guard select(whenFocusIs: "Sous-titres") else { return }
        sleep(2)
        log("PANEL", "from Sous-titres opened on \(focus()?.text ?? "-")")
        remote.press(.menu)
        sleep(1)
        press(.up)
        for _ in 0..<3 where app.state == .runningForeground && app.buttons["Audio"].exists { remote.press(.menu); sleep(1) }
    }

    /// Not a focus route: screenshots of subtitles as the player draws them, and of the settings that style them.
    func testRoute7SubtitleLook() {
        let link = "https://github.com/ietf-wg-cellar/matroska-test-files/raw/master/test_files/test5.mkv"
        // Styles passed as launch arguments: they override the stored choice for this launch only.
        let styles = ["defaut": [], "grande-fond": ["-app.preferences.subtitleSize", "large", "-app.preferences.subtitleBackground", "YES"]]
        for (name, arguments) in styles.sorted(by: { $0.key < $1.key }) {
            launch(nil, route: "sous-titres-\(name)", extra: ["-plaidDebugPlayURL", link] + arguments)
            for index in 1...5 {
                shot("sous-titres-\(name)-\(index)")
                sleep(1)
            }
        }
        launch("settings", route: "reglages-sous-titres")
        sweep(.down, 2)
        press(.right)
        shot("reglages-lecture-haut")
        sweep(.down, 6)
        shot("reglages-lecture-bas")
    }

    /// "Déconnexion" must ask first. The dialog is closed with Menu: nothing in it is ever selected.
    func testRoute8SignOutAsksFirst() {
        launch("settings", route: "deconnexion")
        let signOut = app.buttons["signOutAsksFirst"]
        guard signOut.waitForExistence(timeout: 5) else { return log("SKIPPED", "no sign-out button with a confirmation") }
        for _ in 0..<3 where !signOut.hasFocus { press(.right) }
        guard signOut.hasFocus else { return log("SKIPPED", "sign-out not focused: nothing selected") }
        remote.press(.select)
        sleep(2)
        shot("deconnexion-dialogue")
        // The dialog's title is not exposed as a static text: its confirm button is the proof.
        let asked = app.buttons["Se déconnecter"].exists
        remote.press(.menu)
        sleep(2)
        shot("deconnexion-annulee")
        log("RESULT", "asked first: \(asked), still signed in: \(signOut.exists)")
        XCTAssertTrue(asked)
        XCTAssertTrue(signOut.exists)
    }

    /// Every destination as it looks, and the rail opened and walked.
    func testRoute9EveryTab() {
        for tab in ["movies", "series", "myList", "search", "profiles", "settings", "home"] {
            launch(tab, route: "onglet-\(tab)")
            XCTAssertNotNil(focus(), "\(tab) opens with nothing focused")
        }
        // On a page root Menu opens the rail; nothing is selected in it.
        remote.press(.menu)
        sleep(1)
        shot("barre-ouverte")
        sweep(.up, 2)
        sweep(.down, 6)
        sweep(.up, 6)
        press(.right)
        XCTAssertGreaterThan(focus()?.frame.minX ?? 0, Self.railWidth, "right from the rail left the focus in it")
    }

    func testRoute5HomeAndTitle() {
        launch("home", route: "accueil")
        sweep(.down, 7)
        sweep(.right, 3)
        sweep(.left, 3)
        sweep(.up, 7)
        launch(nil, route: "fiche", extra: ["-plaidDebugTitle", "movie:tt1254207"])
        sweep(.down, 6)
        sweep(.right, 5)
        sweep(.left, 5)
        sweep(.up, 6)
        sweep(.right, 6)
        sweep(.left, 6)
    }

    /// Films: the platform row, then the studio row, each seen with its first card focused (ADR 0042).
    func testRoute10BrandRows() {
        launch("movies", route: "marques")
        for (wanted, name) in [("Netflix", "marques-plateformes"), ("Marvel Studios", "marques-studios")] {
            var presses = 0
            while focus()?.label != wanted, presses < 10 {
                press(.down)
                presses += 1
            }
            XCTAssertEqual(focus()?.label, wanted, "\(wanted) never took focus going down the Films page")
            sleep(2)
            shot(name)
        }
    }

    /// A saga page: its hero, then the row of films walked both ways (ADR 0043).
    func testRoute11Saga() {
        launch(nil, route: "saga", extra: ["-plaidDebugTitle", "saga:10"])
        sweep(.down, 2)
        shot("saga-films")
        sweep(.right, 4)
        shot("saga-films-droite")
        sweep(.left, 4)
        sweep(.up, 3)
    }

    /// The pricing page: opens on the buy button, the offers above take the focus and the choice (ADR 0050).
    func testRoute14Paywall() {
        launch(nil, route: "tarifs", extra: ["-plaidDebugPaywall", "YES"])
        sleep(3)
        // Down to the offers, then across them: the focused one becomes the chosen one.
        var presses = 0
        while !(focus()?.label.hasPrefix("Ultra") ?? false), presses < 4 {
            press(.down)
            presses += 1
        }
        press(.right)
        sleep(1)
        shot("tarifs-pro")
        press(.right)
        sleep(1)
        shot("tarifs-free")
        press(.down)
        shot("tarifs-bouton")
        log("BUY", focus()?.label ?? "-")
        sweep(.up, 2)
        shot("tarifs-periode")
    }

    /// Search results as rows (ADR 0072): films then series, each with « Voir tout » on its title line, which opens the
    /// row's own grid.
    func testRoute13SearchResults() {
        launch("search", route: "rangees", extra: ["-plaidDebugSearch", "dune"])
        sleep(10)
        shot("rangees")
        let films = app.staticTexts["Films"], series = app.staticTexts["Séries"]
        XCTAssertTrue(films.exists && series.exists, "the Films and Séries rows are missing")
        if films.exists && series.exists {
            XCTAssertLessThan(films.frame.minY, series.frame.minY, "the films do not come first")
        }
        var presses = 0
        while focus()?.label == "Clavier", presses < 3 {
            press(.down)
            presses += 1
        }
        // Down from the keyboard lands on a film, not on the link above the films; « up » from a film reaches it.
        XCTAssertNotEqual(focus()?.label, "Voir tout", "down from the keyboard landed on « Voir tout », not on a film")
        press(.right)
        press(.up)
        XCTAssertEqual(focus()?.label, "Voir tout", "up from a film does not reach « Voir tout »")
        shot("rangees-voir-tout-focus")
        press(.down)
        XCTAssertNotEqual(focus()?.label, "Voir tout", "down from « Voir tout » did not return to the films")
        // Down the page: from the films to the series' cards, not to the series' link.
        press(.down)
        XCTAssertNotEqual(focus()?.label, "Voir tout", "down from the films landed on the series' « Voir tout »")
        press(.up)
        XCTAssertEqual(focus()?.label, "Voir tout", "up from a series does not reach its « Voir tout »")
        guard select(whenFocusIs: "Voir tout") else { return }
        sleep(8)
        shot("rangees-voir-tout")
        XCTAssertTrue(app.staticTexts["Résultats pour « dune »"].exists, "« Voir tout » did not open the films grid")
        sweep(.down, 3)
        remote.press(.menu)
        sleep(2)
        XCTAssertEqual(focus()?.label, "Voir tout", "back from the grid, the focus is not on « Voir tout »")
    }

    /// Star Wars and Marvel: up to the order pills, pick the story order, back down to its first title (ADR 0044).
    func testRoute12SagaStoryOrder() {
        for (collection, first) in [("10", "1 : Star Wars, épisode I"), ("86311", "1 : Les Yeux du Wakanda")] {
            launch(nil, route: "ordre-\(collection)", extra: ["-plaidDebugTitle", "saga:\(collection)"])
            press(.up)
            press(.right)
            XCTAssertEqual(focus()?.label, "Ordre de l'histoire", "the story pill is not right of the release pill")
            remote.press(.select)
            sleep(6)
            shot("ordre-\(collection)-histoire")
            log("FIRST", focus()?.label ?? "-")
            XCTAssertTrue(focus()?.label.hasPrefix(first) == true,
                          "picking the order did not move to its first title")
            sweep(.right, 3)
        }
    }

    /// Menu must first go back, then open the rail, then leave the app.
    func testRoute6MenuLeavesTheApp() {
        launch(nil, route: "menu", extra: ["-plaidDebugTitle", "movie:tt1254207"])
        var presses = 0
        while app.state == .runningForeground, presses < 8 {
            remote.press(.menu)
            presses += 1
            sleep(3)
            // Once the app has left the foreground it cannot be queried: check the state first.
            let inApp = app.state == .runningForeground
            log("MENU", "press \(presses) \(inApp ? "still in the app, focus \(focus()?.text ?? "-")" : "app left the foreground")")
        }
        log("RESULT", app.state == .runningForeground ? "still in the app after \(presses) Menu presses" : "left the app after \(presses) Menu presses")
    }

    /// ADR 0082: a burst of Menu presses from a title page never leaves the app; Menu presses a viewer waits
    /// between still do, from Films through Accueil. The app's own state is the judge, not the focus log.
    func testRoute20MenuBurstStaysInTheApp() {
        launch(nil, route: "menu-burst", extra: ["-plaidDebugTitle", "movie:tt1254207"])
        for _ in 0..<6 { remote.press(.menu); usleep(250_000) }
        sleep(2)
        XCTAssertEqual(app.state, .runningForeground, "a burst of six Menu presses left the app")
        log("RESULT", "after the burst: \(app.state == .runningForeground ? "still in the app" : "left")")
        app.terminate()

        launch("movies", route: "menu-settled")
        // The page must hold the focus first: a Menu while it loads reaches nothing.
        for _ in 0..<10 where focus() == nil { sleep(1) }
        remote.press(.menu)
        sleep(2)
        XCTAssertEqual(focus()?.label, "Films", "Menu on the page root did not open the rail on Films")
        remote.press(.menu)
        sleep(2)
        XCTAssertEqual(focus()?.label, "Accueil", "settled Menu on Films did not move the rail to Accueil")
        XCTAssertEqual(app.state, .runningForeground, "Menu on Films left the app")
        remote.press(.menu)
        // The simulator reports the move to the background late: wait for it rather than poll a few times.
        let left = app.wait(for: .runningBackgroundSuspended, timeout: 15) || app.state != .runningForeground
        XCTAssertTrue(left, "settled Menu on Accueil did not leave the app")
        log("RESULT", "Films: rail, Accueil, \(left ? "left" : "stayed")")
    }

    /// Ma liste (owner report, 2026-12-01): « up » from any card of « Prochains épisodes » reaches the calendar button
    /// at the far right; « left » from the first card opens the rail; a long run « down » in the rail stays in it;
    /// then the calendar: its days, and « right » into the agenda of the focused day.
    func testRoute15MyListRailAndCalendar() {
        launch("myList", route: "ma-liste", extra: ["-plaidDebugFollow", Self.airingSeries])
        sleep(6)
        let calendar = "Calendrier des sorties"
        let search = "Rechercher dans Ma liste"
        let header = [calendar, search]
        var presses = 0
        while !(focus()?.frame.height ?? 999 < 400), presses < 4 { press(.up); presses += 1 }
        guard focus()?.label != calendar else { return XCTFail("no « Prochains épisodes » row under the button") }
        for card in 0..<3 {
            press(.up)
            XCTAssertTrue(header.contains(focus()?.label ?? ""), "up from upcoming card \(card + 1) did not reach the title row")
            press(.down)
            press(.right)
        }
        shot("ma-liste-bouton")
        // Back to the first card, then left: the rail.
        sweep(.left, 8)
        XCTAssertLessThan(focus()?.frame.minX ?? 999, Self.railWidth, "left from the first card did not open the rail")
        sweep(.down, 10)
        XCTAssertLessThan(focus()?.frame.minX ?? 999, Self.railWidth, "a run down the rail left it")
        sweep(.up, 10)
        XCTAssertLessThan(focus()?.frame.minX ?? 999, Self.railWidth, "a run up the rail left it")
        press(.right)
        XCTAssertGreaterThan(focus()?.frame.minX ?? 0, Self.railWidth, "right from the rail left the focus in it")
        // The title row: « Rechercher dans Ma liste » right of « Calendrier » (ADR 0069).
        while !header.contains(focus()?.label ?? ""), presses < 12 { press(.up); presses += 1 }
        if focus()?.label == search { press(.left) }
        XCTAssertEqual(focus()?.label, calendar)
        press(.right)
        XCTAssertEqual(focus()?.label, search, "the search field is not right of « Calendrier »")
        press(.left)
        // The calendar: every day takes focus, a day without a release included (ADR 0069).
        guard select(whenFocusIs: calendar) else { return }
        sleep(4)
        shot("calendrier")
        var freeDays = 0
        for _ in 0..<6 {
            press(.right)
            if focus()?.label.hasSuffix("aucune sortie") == true { freeDays += 1 }
        }
        XCTAssertGreaterThan(freeDays, 0, "no day without a release took focus walking a week")
        shot("calendrier-jour-libre")
        sweep(.down, 3)
        sweep(.up, 6)
        shot("calendrier-haut")
        remote.press(.menu)
        sleep(1)
    }

    /// Réglages (owner report, 2026-12-02): from anywhere in a section's pane, « left » lands on the sections list, not on
    /// the rail. Each section is entered, walked to the bottom of its pane, and left with the fewest « left » presses.
    func testRoute16SettingsLeftReturnsToMenu() {
        launch("settings", route: "reglages-gauche")
        for section in 0..<5 {
            press(.right)
            for step in 0..<8 {
                press(.down)
                // One « left » from a pane element with nothing to its left reaches the sections list; a row with several
                // controls may need one press per control, never more than two.
                var lefts = 0
                while !(focus().map { Self.sidebarTitles.contains(where: $0.label.hasPrefix) } ?? false), lefts < 3 {
                    press(.left)
                    lefts += 1
                }
                XCTAssertTrue(focus().map { Self.sidebarTitles.contains(where: $0.label.hasPrefix) } ?? false,
                              "section \(section), step \(step): left did not return to the sections list (focus \(focus()?.text ?? "-"))")
                press(.right)
            }
            for _ in 0..<4 where !(focus().map { Self.sidebarTitles.contains(where: $0.label.hasPrefix) } ?? false) { press(.left) }
            press(.down)
        }
    }

    /// Ma liste, « Rechercher dans Ma liste » (ADR 0071): a click opens Apple's keyboard at once, with no prompt before it.
    /// The keyboard is closed with Menu: nothing is searched.
    func testRoute17MyListSearchPrompt() {
        launch("myList", route: "ma-liste-recherche")
        sleep(6)
        let search = "Rechercher dans Ma liste"
        var presses = 0
        while focus()?.label != search, presses < 10 {
            if focus()?.label == "Calendrier des sorties" { press(.right) } else { press(.up) }
            presses += 1
        }
        XCTAssertEqual(focus()?.label, search, "the search field never took focus in the title row")
        remote.press(.select)
        sleep(3)
        shot("ma-liste-recherche-saisie")
        XCTAssertFalse(app.alerts.firstMatch.exists, "a prompt opened before the keyboard")
        XCTAssertTrue(app.keyboards.firstMatch.exists || app.textFields.firstMatch.exists, "Apple's keyboard did not open")
        remote.press(.menu)
        sleep(2)
        XCTAssertEqual(focus()?.label, search, "closing the keyboard did not give the focus back to the field")
    }

    /// Episodes open the series on the episode (owner report, 2026-12-02): « Prochains épisodes » and the calendar.
    func testRoute19EpisodeOpensOnItsCard() {
        launch("myList", route: "episode", extra: ["-plaidDebugFollow", Self.airingSeries])
        sleep(8)
        let first = focus()
        XCTAssertNotNil(first?.label.contains("S"), "no upcoming episode took the focus")
        log("UPCOMING", first?.text ?? "-")
        remote.press(.select)
        sleep(14)
        shot("episode-fiche")
        let landed = focus()
        log("LANDED", landed?.text ?? "-")
        // An episode card reads « 7. Title »: the series page opens on it, not on its « Lecture » button.
        XCTAssertTrue(landed?.label.range(of: #"^\d+\. "#, options: .regularExpression) != nil,
                      "the series page did not focus the episode card (focus: \(landed?.text ?? "-"))")
        remote.press(.menu)
        sleep(2)
    }

    /// A misspelt search (ADR 0069): « down » from the keyboard must land on a filter, not on the correction.
    func testRoute18CorrectionKeepsTheFocusPath() {
        launch("search", route: "correction", extra: ["-plaidDebugSearch", "Hunnger Game"])
        sleep(20)
        shot("correction")
        var presses = 0
        while focus()?.label == "Clavier", presses < 4 {
            press(.down)
            presses += 1
        }
        // The keyboard has two rows: one « down » inside it, the next onto a title of the first row.
        XCTAssertLessThanOrEqual(presses, 2, "« down » from the keyboard needed more than two presses to leave it")
        XCTAssertFalse(focus()?.label.hasPrefix("Rechercher") ?? true, "the correction took the first « down »")
        // The way back to the typed text waits after the rows.
        XCTAssertTrue(app.buttons["Rechercher « Hunnger Game » tel quel"].exists)
        shot("correction-resultats")
    }

    // MARK: - Editor (never saved)

    private func openEditorIfSafe() {
        sweep(.right, 6)
        guard let focused = focus(), focused.label == "Ajouter un profil" else {
            log("SKIPPED", "editor: no \"Ajouter un profil\" card (profile limit reached), not opening a real profile")
            return
        }
        remote.press(.select)
        sleep(2)
        route = "editeur"
        shot("editeur")
        sweep(.up, 5)
        for _ in 0..<5 {
            sweep(.right, 4)
            sweep(.left, 8)
            press(.down)
        }
        sweep(.up, 5)
        // Menu closes the editor without saving.
        remote.press(.menu)
        sleep(1)
    }

    /// Owner report (2026-12-03): with one source, « Actualiser » could not be reached. Every control of the picker
    /// must be, whatever the number of sources.
    func testRoute20SourcePickerReachesEverything() {
        for (fixture, name) in [("one", "une"), ("few", "quelques"), ("worst", "beaucoup")] {
            launch(nil, route: "sources-\(name)", extra: ["-plaidDebugTitle", "movie:tt1254207", "-plaidDebugSources", fixture])
            sleep(8)
            auditReachability()
        }
    }

    // Every page a viewer stays on: nothing on screen may be out of the remote's reach. One test per page, so a lost
    // connection to the Apple TV costs one page, not the run.
    func testRoute21aHomeIsReachable() { reach("home", "accueil-atteignable", screens: 4) }
    func testRoute21bFilmIsReachable() { reach(nil, "fiche-atteignable", ["-plaidDebugTitle", "movie:tt1254207"], screens: 3) }
    func testRoute21cSeriesIsReachable() { reach(nil, "serie-atteignable", ["-plaidDebugTitle", "series:tt0903747"], screens: 3) }
    func testRoute21dMyListIsReachable() {
        reach("myList", "ma-liste-atteignable", ["-plaidDebugFollow", Self.airingSeries], screens: 2)
    }
    func testRoute21eCalendarIsReachable() {
        reach("myList", "calendrier-atteignable", ["-plaidDebugFollow", Self.airingSeries, "-plaidDebugCalendar", "YES"])
    }
    func testRoute21fSettingsIsReachable() { reach("settings", "reglages-atteignable") }
    func testRoute21gSearchIsReachable() { reach("search", "recherche-atteignable", ["-plaidDebugSearch", "dune"], screens: 2) }
    func testRoute21hFilmsTabIsReachable() { reach("movies", "films-atteignable", screens: 3) }
    func testRoute21iSeriesTabIsReachable() { reach("series", "series-atteignable", screens: 3) }
    func testRoute21jProfilesIsReachable() { reach("profiles", "profils-atteignable") }
    func testRoute21kPaywallIsReachable() { reach(nil, "tarifs-atteignable", ["-plaidDebugPaywall", "YES"]) }
    func testRoute21lSagaIsReachable() { reach(nil, "saga-atteignable", ["-plaidDebugTitle", "saga:10"], screens: 2) }

    /// The player, paused so its controls stay: the controls, then the audio and subtitle panels. Played as a bare
    /// link, so nothing reaches the profile's history; opening a panel changes nothing.
    func testRoute21mPlayerIsReachable() {
        launch(nil, route: "lecteur-atteignable", extra: ["-plaidDebugPlayURL", "https://download.blender.org/durian/movies/Sintel.2010.1080p.mkv"])
        sleep(14)
        guard select(whenFocusIs: "Pause") else { return }
        sleep(1)
        press(.down)
        auditReachability(wake: .down)
        for panel in ["Audio", "Sous-titres"] {
            guard steer(to: panel, wake: .down), select(whenFocusIs: panel) else { continue }
            sleep(2)
            route = "lecteur-\(panel.lowercased())-atteignable"
            auditReachability()
            remote.press(.menu)
            sleep(1)
        }
        for _ in 0..<3 where app.state == .runningForeground && app.buttons["Audio"].exists { remote.press(.menu); sleep(1) }
    }

    private func reach(_ tab: String?, _ route: String, _ extra: [String] = [], screens: Int = 1) {
        launch(tab, route: route, extra: extra)
        sleep(8)
        auditReachability(screens: screens)
    }

    // MARK: - Reachability

    /// Goes to every enabled control on screen as a viewer would: towards it, one press at a time. Fails for each one
    /// the focus cannot be brought to (`UNREACHABLE`). Then moves down and does it again for what came on screen, as
    /// many times as `screens`. The rail is left out: route 9 covers it.
    /// shortcut: steering is greedy (the longer way first, then the other), so a control behind a detour no viewer
    /// would guess is reported too; that is the point.
    private func auditReachability(screens: Int = 1, wake: XCUIRemote.Button? = nil) {
        var checked = Set<String>(), missed: [String] = []
        explainsEdges = false
        for screen in 0..<screens {
            let start = focus()?.label
            // A page can change under the focus (a settings pane follows its menu): a control that is gone is looked
            // for again from where this screen started.
            for label in controlsOnScreen().subtracting(checked).sorted() {
                checked.insert(label)
                if !steer(to: label, wake: wake) && !(start.map { steer(to: $0, wake: wake) } == true && steer(to: label, wake: wake)) {
                    missed.append(label)
                }
            }
            // Further down the page, if there is one.
            guard screen + 1 < screens, (0..<3).map({ _ in press(.down) }).contains(true) else { break }
        }
        explainsEdges = true
        for label in missed { log("UNREACHABLE", label) }
        if !missed.isEmpty { shot("\(route)-inatteignable") }
        XCTAssertTrue(missed.isEmpty, "\(route): out of the remote's reach: \(missed.joined(separator: ", "))")
    }

    /// Brings the focus to the control with this label, pressing towards where it is now (pages scroll under the
    /// focus): the longer way first, and only moves that bring the focus closer are kept, the others are undone.
    /// `wake` is pressed when the control is not there any more (the player's controls hide when idle).
    private func steer(to label: String, maxPresses: Int = 60, wake: XCUIRemote.Button? = nil) -> Bool {
        var visited = Set<String>()
        for _ in 0..<maxPresses {
            guard let from = focus() else { return gaveUp(label, "nothing has the focus") }
            if from.label == label { return true }
            visited.insert(from.label)
            // The system keyboard is one element whose inner moves cannot be seen: leave it by its bottom row.
            if from.label == "Clavier" {
                remote.press(.down)
                usleep(700_000)
                continue
            }
            guard let frame = frame(of: label) else {
                guard let wake else { return gaveUp(label, "it is not on the page any more (focus on \(from.text))") }
                remote.press(wake)
                usleep(700_000)
                continue
            }
            // A card is one focusable element that holds others (its title, a badge): being on the card is being there.
            if from.frame.contains(CGPoint(x: frame.midX, y: frame.midY)), from.frame.width < 1900 { return true }
            let gap = Self.gap(from.frame, frame)
            let horizontal: XCUIRemote.Button? = gap.width == 0 ? nil : (frame.midX > from.frame.midX ? .right : .left)
            let vertical: XCUIRemote.Button? = gap.height == 0 ? nil : (frame.midY > from.frame.midY ? .down : .up)
            let order = (gap.width >= gap.height ? [horizontal, vertical] : [vertical, horizontal]).compactMap { $0 }
            let closer = order.contains { button in
                guard press(button), stayedInPage() else { return false }
                guard let now = focus(), let target = self.frame(of: label) else { return true }
                let after = Self.gap(now.frame, target)
                // Closer, or somewhere new: a list scrolls under a focus that stays in place.
                if now.label == label || after.width + after.height < gap.width + gap.height || !visited.contains(now.label) {
                    return true
                }
                press(Self.opposite(button))
                return false
            }
            guard closer else {
                return gaveUp(label, "at [\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))], no press from \(from.text) brings the focus closer")
            }
        }
        return gaveUp(label, "still not there after \(maxPresses) presses")
    }

    private func gaveUp(_ label: String, _ reason: String) -> Bool {
        log("STEER", "\(label): \(reason)")
        return false
    }

    /// Where the control with this label is, in the page: the rail's icons carry the names of pages (« Ma liste »).
    private func frame(of label: String) -> CGRect? {
        let named = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
        return named.lazy.filter(\.exists).map(\.frame).first { !Self.isInRail($0) }
    }

    /// How far apart two frames are on each axis, centre to centre; zero when one's centre lies within the other
    /// (a focused card is drawn larger and overlaps its neighbours: overlapping is not being in line).
    private static func gap(_ lhs: CGRect, _ rhs: CGRect) -> CGSize {
        let inColumn = (lhs.minX...lhs.maxX).contains(rhs.midX) || (rhs.minX...rhs.maxX).contains(lhs.midX)
        let inRow = (lhs.minY...lhs.maxY).contains(rhs.midY) || (rhs.minY...rhs.maxY).contains(lhs.midY)
        return CGSize(width: inColumn ? 0 : abs(lhs.midX - rhs.midX), height: inRow ? 0 : abs(lhs.midY - rhs.midY))
    }

    private static func opposite(_ button: XCUIRemote.Button) -> XCUIRemote.Button {
        switch button {
        case .up: .down
        case .down: .up
        case .left: .right
        default: .left
        }
    }

    /// The rail is not the page: a move that opened it is undone and does not count.
    private func stayedInPage() -> Bool {
        guard let frame = focus()?.frame, Self.isInRail(frame) else { return true }
        press(.right)
        return false
    }

    /// The rail's icons: within its width when it is closed, from 10 pt of the edge when it is open. The player's
    /// « Audio » button, 42 pt from the edge and wider than the rail, is not one of them.
    private static func isInRail(_ frame: CGRect) -> Bool {
        frame.maxX <= railWidth || (frame.minX < 30 && frame.maxX <= 260)
    }

    /// Labels of the enabled buttons and fields wholly on screen and on top (not under a cover), outside the rail.
    private func controlsOnScreen() -> Set<String> {
        let screen = app.windows.firstMatch.frame
        let elements = app.buttons.allElementsBoundByIndex + app.textFields.allElementsBoundByIndex
        return Set(elements.compactMap { element in
            guard element.exists, element.isEnabled, element.isHittable, !element.label.isEmpty else { return nil }
            let frame = element.frame
            guard !frame.isEmpty, screen.contains(frame), frame.maxX > Self.railWidth else { return nil }
            return element.label
        })
    }

    // MARK: - Remote

    private func launch(_ tab: String?, route: String, extra: [String] = []) {
        self.route = route
        step = 0
        app.launchArguments = (tab.map { ["-plaidDebugTab", $0] } ?? []) + extra
        app.launch()
        sleep(6)
        shot("\(route)-start")
        log("START", focus()?.text ?? "-")
    }

    private func sweep(_ button: XCUIRemote.Button, _ count: Int) {
        for _ in 0..<count { press(button) }
    }

    /// Whether the focus moved.
    @discardableResult
    private func press(_ button: XCUIRemote.Button) -> Bool {
        let before = focus()
        remote.press(button)
        usleep(700_000)
        let after = focus()
        step += 1
        let name = Self.name(button)
        if before == after, let from = before {
            // The system keyboard is one element: moves between its keys are invisible from here.
            guard from.label != "Clavier" else {
                log("KEYBOARD", "\(step) \(name) inside the keyboard")
                return false
            }
            guard explainsEdges else {
                log("EDGE", "\(step) \(name) from \(from.text)")
                return false
            }
            let targets = candidates(from: from, toward: button)
            if let aligned = targets.first(where: \.aligned) {
                log("TRAP", "\(step) \(name) from \(from.text) although \(aligned.text) is straight that way")
                shot("\(route)-trap-\(step)")
            } else if let near = targets.first {
                // Something lies that way but off the axis: a trap when it belongs to the same page area.
                log("OFFAXIS", "\(step) \(name) from \(from.text) although \(near.text) is that way, off the axis")
            } else {
                log("EDGE", "\(step) \(name) from \(from.text)")
            }
            return false
        } else {
            log("MOVE", "\(step) \(name) \(before?.text ?? "-") -> \(after?.text ?? "-")")
            return before != after
        }
    }

    private func focus() -> Focus? {
        let element = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        guard element.exists else { return nil }
        return Focus(label: element.label.isEmpty ? element.identifier : element.label, frame: element.frame)
    }

    /// Played as a bare link: played by title, it was written into the profile's history.
    private static let demoFilm = "https://archive.org/download/BigBuckBunny_124/Content/big_buck_bunny_720p_surround.mp4"
    /// Long-running series with episodes announced most weeks: they fill « Prochains épisodes » and the calendar.
    private static let airingSeries = "tmdb:1416,tmdb:4614,tmdb:2734,tmdb:456,tmdb:1434,tmdb:60625,tmdb:37854,tmdb:95479,tmdb:2190,tmdb:1622"
    private static let sidebarTitles = ["Compte", "Métadonnées", "Lecture", "Extensions", "À propos"]

    /// Right edge of the navigation rail: its icons are never the target of a move inside a page.
    private static let railWidth: CGFloat = 110

    /// Enabled buttons and fields lying entirely beyond the focused element in the pressed direction, on screen and
    /// outside the rail. `aligned` means the element overlaps the axis of the move, so the focus engine should reach it.
    private func candidates(from: Focus, toward button: XCUIRemote.Button) -> [(text: String, aligned: Bool)] {
        let screen = app.windows.firstMatch.frame
        let elements = app.buttons.allElementsBoundByIndex + app.textFields.allElementsBoundByIndex + app.cells.allElementsBoundByIndex
        let origin = from.frame
        return elements.compactMap { element in
            // The screen can change between the query and the read (a panel closing): skip what is gone.
            // Not hittable: under a cover, so not where a move can land.
            guard element.exists, element.isEnabled, element.isHittable else { return nil }
            let frame = element.frame
            guard !frame.isEmpty, screen.contains(frame), frame != origin, frame.maxX > Self.railWidth else { return nil }
            let overlapsColumn = frame.maxX > origin.minX && frame.minX < origin.maxX
            let overlapsRow = frame.maxY > origin.minY && frame.minY < origin.maxY
            let beyond: Bool, aligned: Bool
            switch button {
            case .down: (beyond, aligned) = (frame.minY >= origin.maxY - 1, overlapsColumn)
            case .up: (beyond, aligned) = (frame.maxY <= origin.minY + 1, overlapsColumn)
            case .right: (beyond, aligned) = (frame.minX >= origin.maxX - 1, overlapsRow)
            case .left: (beyond, aligned) = (frame.maxX <= origin.minX + 1, overlapsRow)
            default: (beyond, aligned) = (false, false)
            }
            return beyond ? (Focus(label: element.label, frame: frame).text, aligned) : nil
        }
    }

    /// Presses select only on the expected element: a route that lost its way must not click whatever has the focus.
    private func select(whenFocusIs label: String) -> Bool {
        guard let focused = focus(), focused.label == label else {
            log("SKIPPED", "focus is not on \"\(label)\": nothing selected")
            return false
        }
        remote.press(.select)
        return true
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func log(_ kind: String, _ text: String) {
        print("AUDIT|\(route)|\(kind)|\(text)")
    }

    private static func name(_ button: XCUIRemote.Button) -> String {
        switch button {
        case .up: "up"
        case .down: "down"
        case .left: "left"
        case .right: "right"
        default: "other"
        }
    }
}
