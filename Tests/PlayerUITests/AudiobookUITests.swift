// SPDX-License-Identifier: MPL-2.0
#if (os(iOS) || os(tvOS)) && targetEnvironment(simulator)
import XCTest

/// Use a fresh, disposable simulator and scripts/audiobookshelf-fixture.py.
@MainActor
final class AudiobookUITests: XCTestCase {
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    #if os(tvOS)
    private func connectBooks(_ app: XCUIApplication) {
        let remote = XCUIRemote.shared
        let source = app.buttons["listening.source"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 30))
        for _ in 0..<4 where !source.hasFocus { remote.press(.down) }
        XCTAssertTrue(source.hasFocus)
        remote.press(.select)
        let fields = [(app.textFields["listening.address"].firstMatch, "http://127.0.0.1:18796"),
                      (app.textFields["listening.username"].firstMatch, "Alex"),
                      (app.secureTextFields["listening.password"].firstMatch, "listen")]
        for (field, value) in fields {
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            if !field.hasFocus { remote.press(.down) }
            XCTAssertTrue(field.wait(for: \.hasFocus, toEqual: true, timeout: 6))
            remote.press(.select)
            field.typeText(value)
            remote.press(.menu)
            XCTAssertTrue(field.wait(for: \.hasFocus, toEqual: true, timeout: 6))
        }
        let connect = app.buttons["listening.connect"].firstMatch
        if !connect.hasFocus { remote.press(.down) }
        XCTAssertTrue(connect.wait(for: \.hasFocus, toEqual: true, timeout: 6))
        remote.press(.select)
        let allow = app.buttons["Connect over HTTP"].firstMatch
        XCTAssertTrue(allow.waitForExistence(timeout: 10))
        if !allow.hasFocus { remote.press(.up) }
        XCTAssertTrue(allow.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        remote.press(.select)
        XCTAssertTrue(app.buttons["Show Audiobooks"].firstMatch.wait(for: \.hasFocus, toEqual: true, timeout: 20))
        remote.press(.select)
    }

    /// The series fixture starts a four-minute recording at 1:37.
    func testRemoteListening() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(de)", "-language.interface", "en", "--muted"]
        app.launch()
        connectBooks(app)
        let remote = XCUIRemote.shared
        let resume = app.buttons["home.continueListening"].firstMatch
        // With only an audiobook source, setup can finish on the Library tab.
        if !resume.waitForExistence(timeout: 3) {
            XCTAssertTrue(app.buttons["listening.play"].firstMatch.waitForExistence(timeout: 20))
            remote.press(.up)
            remote.press(.select)
        }
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        capture("Continue Listening")
        if !resume.hasFocus { remote.press(.right) }
        XCTAssertTrue(resume.wait(for: \.hasFocus, toEqual: true, timeout: 6))
        remote.press(.select)
        let toggle = app.buttons["listening.toggle"].firstMatch
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 20))
        capture("Playing")
        remote.press(.menu)
        let expand = app.buttons["listening.expand"].firstMatch
        let mini = app.buttons["listening.miniToggle"].firstMatch
        XCTAssertTrue(mini.wait(for: \.label, toEqual: "Pause", timeout: 6))
        XCTAssertTrue(app.buttons["home.audiobooks"].firstMatch.exists)
        XCTAssertFalse(toggle.exists)
        func elapsed() throws -> Int {
            let label = expand.label
            XCTAssertTrue(label.contains("Hafenfunk – Folge 210 – Wurzeln"), label)
            let match = try XCTUnwrap(label.firstMatch(of: /(\d+):(\d\d) \/ 4:00/), label)
            return try XCTUnwrap(Int(match.1)) * 60 + XCTUnwrap(Int(match.2))
        }
        let initial = try elapsed()
        XCTAssertGreaterThanOrEqual(initial, 97)
        capture("Browsing while listening")
        Thread.sleep(forTimeInterval: 2)
        let advanced = try elapsed()
        XCTAssertGreaterThan(advanced, initial)
        remote.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8))
        Thread.sleep(forTimeInterval: 7)
        app.activate()
        XCTAssertTrue(mini.wait(for: \.label, toEqual: "Pause", timeout: 8))
        let returned = try elapsed()
        XCTAssertGreaterThanOrEqual(returned - advanced, 6)
        capture("Back from tvOS Home")
        for _ in 0..<3 where !expand.hasFocus { remote.press(.down) }
        XCTAssertTrue(expand.wait(for: \.hasFocus, toEqual: true, timeout: 6))
        remote.press(.select)
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 6))
        capture("Reopened")
        remote.press(.menu)
        XCTAssertTrue(expand.waitForExistence(timeout: 6))
        XCTAssertGreaterThanOrEqual(try elapsed(), returned)
        remote.press(.playPause)
        XCTAssertTrue(mini.wait(for: \.label, toEqual: "Play", timeout: 6))
        let paused = try elapsed()
        capture("Paused")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(try elapsed(), paused)
        for _ in 0..<3 where !expand.hasFocus { remote.press(.down) }
        remote.press(.right)
        XCTAssertTrue(mini.wait(for: \.hasFocus, toEqual: true, timeout: 6))
        remote.press(.select)
        XCTAssertTrue(mini.wait(for: \.label, toEqual: "Pause", timeout: 6))
        Thread.sleep(forTimeInterval: 2)
        XCTAssertGreaterThan(try elapsed(), paused)
        remote.press(.right)
        let stop = app.buttons["listening.stop"].firstMatch
        XCTAssertTrue(stop.wait(for: \.hasFocus, toEqual: true, timeout: 6))
        remote.press(.select)
        XCTAssertTrue(expand.waitForNonExistence(timeout: 8))
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        capture("Stopped")
    }
    #else
    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 35), element.description)
        element.tap()
    }

    private func checkDownload(in app: XCUIApplication, german: Bool, background: Bool = false, keep: Bool = false) {
        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Die letzte Fähre")).firstMatch
        tap(book)
        let offer = app.buttons["book.download"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 30))
        if !offer.isHittable { app.swipeUp() }
        capture("Offer")
        tap(offer)
        let confirm = app.buttons[german ? "Hörbuch laden" : "Download Audiobook"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 15))
        let hint = german ? "Du kannst die App wechseln" : "You can switch apps"
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", hint)).firstMatch.exists)
        capture("Confirm")
        tap(confirm)
        if background {
            let pause = app.buttons["Pause"].firstMatch
            tap(pause)
            let resume = app.buttons[german ? "Fortsetzen" : "Resume"].firstMatch
            XCTAssertTrue(resume.waitForExistence(timeout: 12))
            capture("Paused")
            tap(resume)
            XCTAssertTrue(pause.waitForExistence(timeout: 12))
            capture("Downloading")
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10)
                || app.state == .runningBackgroundSuspended)
            // Allow a lock, a full transfer and an unlock on slower simulators
            // before interacting with Kater again.
            sleep(120)
            app.activate()
        }
        let available = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@", german ? "Offline verfügbar" : "Available Offline")).firstMatch
        XCTAssertTrue(available.waitForExistence(timeout: background ? 15 : 35))
        capture("Saved")
        if keep { return }
        let menu = app.buttons["book.downloadOptions"].firstMatch
        if !menu.isHittable { app.swipeUp() }
        tap(menu)
        let delete = app.buttons[german ? "Download löschen" : "Delete Download"].firstMatch
        tap(delete)
        let remove = app.buttons[german ? "Download entfernen" : "Remove Download"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 15))
        let cancel = app.buttons[german ? "Abbrechen" : "Cancel"].firstMatch
        if cancel.exists && cancel.isHittable {
            tap(cancel)
        } else {
            // A compact popover has a separate dismissal surface. Wait for
            // presentation to finish before tapping outside the dialog.
            let outside = app.otherElements["PopoverDismissRegion"].firstMatch
            XCTAssertTrue(remove.wait(for: \.isHittable, toEqual: true, timeout: 10))
            let surface = outside.exists ? outside : app
            surface.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        }
        XCTAssertTrue(remove.waitForNonExistence(timeout: 10))
        XCTAssertTrue(available.exists)
        tap(app.navigationBars.buttons.firstMatch)
        let downloads = app.descendants(matching: .any)["library.downloads"].firstMatch
        XCTAssertTrue(downloads.waitForExistence(timeout: 15))
        if !downloads.isHittable { app.swipeDown() }
        tap(downloads)
        let play = app.buttons["download.listen"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        capture("Downloads")
        tap(menu)
        tap(delete)
        tap(remove)
        XCTAssertTrue(play.waitForNonExistence(timeout: 15))
        capture("Empty")
    }

    func testListening() throws {
        try exercise(german: true)
    }

    func testEnglishListening() throws {
        try exercise(german: false)
    }

    func testBookDownload() throws {
        try exercise(german: true, download: true)
    }

    /// Run with scripts/audiobookshelf-fixture.py --replace-edition on a fresh simulator.
    func testBookEdition() async throws {
        let german = UIDevice.current.userInterfaceIdiom == .phone
        let app = XCUIApplication()
        func select(_ edition: String) async throws {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:18796/fixture/" + edition)!, timeoutInterval: 5)
            request.httpMethod = "POST"
            let (_, response) = try await URLSession.shared.data(for: request)
            XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        }
        func title(_ text: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        }
        func show(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 20), element.description)
            if !element.isHittable { app.swipeUp() }
        }
        func checkPlayer(_ name: String, chapter: String) {
            let play = app.buttons["listening.play"].firstMatch
            if !play.isHittable { app.swipeDown() }
            tap(play)
            let pause = app.buttons["listening.toggle"].firstMatch
            XCTAssertTrue(pause.waitForExistence(timeout: 30))
            let heading = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", chapter)).firstMatch
            XCTAssertTrue(heading.waitForExistence(timeout: 12))
            XCTAssertTrue(app.staticTexts[name].firstMatch.exists)
            capture("Playing " + name)
            tap(pause)
            tap(app.buttons["listening.collapse"].firstMatch)
            tap(app.buttons["listening.stop"].firstMatch)
            XCTAssertTrue(app.buttons["listening.expand"].firstMatch.waitForNonExistence(timeout: 10))
        }
        try await select("original")
        try exercise(german: german, download: true, keep: true)
        app.terminate()
        try await select("short")
        app.launchArguments = ["-AppleLanguages", german ? "(en)" : "(de)", "-language.interface", german ? "de" : "en"]
        app.launch()
        tap(title("Kurze Überfahrt"))
        let saved = app.buttons["book.savedEdition"].firstMatch
        show(saved)
        let first = app.buttons["listening.chapter.1"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        XCTAssertTrue(first.label.contains("Das Ufer"))
        XCTAssertFalse(app.buttons["book.downloadOptions"].exists)
        capture("Current edition")
        checkPlayer("Kurze Überfahrt", chapter: "Das Ufer")
        show(saved)
        tap(saved)
        let old = app.buttons["listening.chapter.2"].firstMatch
        XCTAssertTrue(old.waitForExistence(timeout: 15))
        XCTAssertTrue(old.label.contains("Nebelbank"))
        XCTAssertTrue(old.isSelected)
        capture("Saved edition")
        checkPlayer("Die letzte Fähre", chapter: "Nebelbank")
        let menu = app.buttons["book.downloadOptions"].firstMatch
        show(menu)
        tap(menu)
        tap(app.buttons[german ? "Download löschen" : "Delete Download"].firstMatch)
        let remove = app.buttons[german ? "Download entfernen" : "Remove Download"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        capture("Remove saved edition")
        let cancel = app.buttons[german ? "Abbrechen" : "Cancel"].firstMatch
        if cancel.exists && cancel.isHittable {
            tap(cancel)
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.5)).tap()
        }
        XCTAssertTrue(remove.waitForNonExistence(timeout: 10))
        XCTAssertTrue(old.exists)
        tap(app.navigationBars.buttons.firstMatch)
        XCTAssertTrue(saved.waitForExistence(timeout: 12))
        XCTAssertTrue(first.label.contains("Das Ufer"))
        app.terminate()
        try await select("original")
        app.launch()
        tap(title("Die letzte Fähre"))
        XCTAssertTrue(menu.waitForExistence(timeout: 15))
        XCTAssertTrue(old.waitForExistence(timeout: 15))
        XCTAssertFalse(saved.exists)
        capture("Original edition restored")
        app.terminate()
        try await select("short")
        app.launch()
        tap(title("Kurze Überfahrt"))
        show(saved)
        tap(saved)
        show(menu)
        tap(menu)
        tap(app.buttons[german ? "Download löschen" : "Delete Download"].firstMatch)
        tap(remove)
        XCTAssertTrue(saved.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons["book.download"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(first.label.contains("Das Ufer"))
        capture("Saved edition removed")
    }

    /// Run separately on a fresh simulator with the fixture's --slow-downloads option.
    func testBackgroundBookDownload() throws {
        try exercise(german: UIDevice.current.userInterfaceIdiom == .phone, download: true, background: true)
    }

    private func exercise(german: Bool, download: Bool = false, background: Bool = false, keep: Bool = false) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-setup.hasConnectedSource", "NO", "-AppleLanguages", german ? "(en)" : "(de)",
                               "-language.interface", german ? "de" : "en"]
        app.launch()
        let library = german ? "Mediathek" : "Library"
        let sources = german ? "Quellen" : "Sources"
        func button(_ name: String) -> XCUIElement { app.buttons["listening." + name].firstMatch }
        let media = app.buttons["welcome.media"].firstMatch
        XCTAssertTrue(app.staticTexts["welcome.introduction"].waitForExistence(timeout: 45))
        XCTAssertFalse(app.staticTexts[german ? "Hörbücher" : "Audiobooks"].exists)
        capture("Welcome")
        tap(media)
        let provider = app.buttons["Audiobookshelf"].firstMatch
        XCTAssertTrue(provider.waitForExistence(timeout: 20))
        capture("Sources")
        tap(provider)
        let address = app.textFields["listening.address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 20))
        capture("SignIn")
        tap(address)
        // Use the form's Next actions. On iPad the keyboard suggestion panel
        // can cover the next field between typing and a coordinate tap.
        address.typeText("http://127.0.0.1:18796\n")
        let user = app.textFields["listening.username"].firstMatch
        user.typeText("Alex\n")
        let password = app.secureTextFields["listening.password"].firstMatch
        password.typeText("listen\n")
        XCTAssertTrue(button("http").waitForExistence(timeout: 20))
        capture("HTTP")
        tap(button("http"))
        XCTAssertTrue(button("enable").wait(for: \.isHittable, toEqual: true, timeout: 35))
        capture("Enable")
        tap(button("enable"))
        XCTAssertTrue(button("play").wait(for: \.isHittable, toEqual: true, timeout: 30))
        capture("Library")
        if download {
            checkDownload(in: app, german: german, background: background, keep: keep)
            return
        }
        if UIDevice.current.userInterfaceIdiom == .phone {
            let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Die letzte Fähre")).firstMatch
            tap(book)
            let current = button("chapter.2")
            XCTAssertTrue(current.waitForExistence(timeout: 20))
            XCTAssertTrue(current.isSelected)
            XCTAssertTrue(button("chapter.3").label.contains("Morgenrot"))
            XCTAssertFalse(button("expand").exists)
            capture("Book chapters")
            tap(app.navigationBars.buttons.firstMatch)
            XCTAssertTrue(current.waitForNonExistence(timeout: 10))
        }
        tap(button("play"))
        XCTAssertTrue(button("toggle").waitForExistence(timeout: 40))
        capture("Player")
        tap(button("toggle"))
        tap(button("forward"))
        tap(button("chapters"))
        let next = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Morgenrot")).firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 15))
        capture("Chapters")
        tap(next)
        tap(button("timer"))
        let chapterEnd = app.buttons[german ? "Kapitelende" : "End of Chapter"].firstMatch
        XCTAssertTrue(chapterEnd.wait(for: \.isHittable, toEqual: true, timeout: 15))
        capture("Timer")
        tap(chapterEnd)
        capture("TimerActive")
        tap(button("collapse"))
        XCTAssertTrue(button("expand").waitForExistence(timeout: 15))
        capture("Mini")
        tap(button("expand"))
        tap(button("collapse"))
        tap(button("stop"))
        XCTAssertTrue(button("play").waitForExistence(timeout: 15))
        tap(app.buttons[german ? "Startseite" : "Home"].firstMatch)
        let resume = app.buttons["home.continueListening"].firstMatch
        let collection = app.buttons["home.audiobooks"].firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        let homeSource = app.buttons["home.listeningSource"].firstMatch
        let active = german ? "Aktiv" : "Active"
        XCTAssertTrue(homeSource.waitForExistence(timeout: 10))
        XCTAssertTrue(homeSource.label.contains("Audiobookshelf") && homeSource.label.contains(active), homeSource.label)
        capture("Continue listening on Home")
        tap(homeSource)
        let visibility = app.switches["listening.visibility"].firstMatch
        XCTAssertTrue(visibility.waitForExistence(timeout: 15))
        tap(button("close"))
        XCTAssertTrue(visibility.waitForNonExistence(timeout: 10))
        tap(collection)
        let books = app.navigationBars[german ? "Hörbücher" : "Audiobooks"].firstMatch
        XCTAssertTrue(books.waitForExistence(timeout: 10))
        tap(books.buttons.firstMatch)
        tap(resume)
        tap(button("toggle"))
        tap(button("collapse"))
        XCTAssertTrue(button("expand").waitForExistence(timeout: 15))
        XCTAssertFalse(resume.exists)
        XCTAssertTrue(collection.exists)
        tap(button("stop"))
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        tap(app.buttons[library].firstMatch)
        tap(app.navigationBars[library].buttons[sources].firstMatch)
        let source = app.buttons["source.provider.Audiobookshelf"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 15))
        XCTAssertTrue(source.label.contains(active), source.label)
        capture("Saved connection")
        tap(source)
        XCTAssertTrue(visibility.waitForExistence(timeout: 15))
        visibility.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: visibility)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 10), .completed)
        capture("Hidden")
        tap(app.navigationBars["Audiobookshelf"].buttons.firstMatch)
        XCTAssertTrue(source.waitForExistence(timeout: 10))
        XCTAssertTrue(source.label.contains(german ? "Ausgeblendet" : "Hidden"), source.label)
        capture("Hidden connection")
        tap(source)
        tap(button("remove"))
        let confirm = button("confirmRemoval")
        XCTAssertTrue(confirm.waitForExistence(timeout: 15))
        let cancel = app.buttons[german ? "Abbrechen" : "Cancel"].firstMatch
        if cancel.exists && cancel.isHittable {
            tap(cancel)
        } else {
            // A compact popover dismisses on a tap outside the confirmation.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        }
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 10))
        tap(button("remove"))
        XCTAssertTrue(confirm.waitForExistence(timeout: 15))
        capture("ConfirmRemoval")
        tap(confirm)
        XCTAssertTrue(media.waitForExistence(timeout: 20))
        tap(media)
        XCTAssertTrue(provider.waitForExistence(timeout: 10))
        XCTAssertFalse(provider.label.contains(active) || provider.label.contains(german ? "Ausgeblendet" : "Hidden"))
    }
    #endif
}
#endif
