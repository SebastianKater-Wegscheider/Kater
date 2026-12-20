// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

/// Use a fresh, disposable iPhone simulator and scripts/audiobookshelf-fixture.py.
@MainActor
final class AudiobookUITests: XCTestCase {
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 35), element.description)
        element.tap()
    }

    func testFirstSource() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-setup.hasConnectedSource", "NO", "-AppleLanguages", "(en)", "-language.interface", "de"]
        app.launch()
        let media = app.buttons["welcome.media"].firstMatch
        XCTAssertTrue(media.waitForExistence(timeout: 45))
        let privacy = app.buttons["privacy.open"].firstMatch
        XCTAssertEqual(privacy.label, "Datenschutz")
        XCTAssertFalse(app.buttons["Audiobookshelf"].exists)
        capture("First source")
        tap(media)
        let books = app.buttons["Audiobookshelf"].firstMatch
        XCTAssertTrue(books.waitForExistence(timeout: 10))
        capture("Media servers")
        tap(books)
        XCTAssertTrue(app.textFields["listening.address"].firstMatch.waitForExistence(timeout: 10))
        tap(app.buttons["listening.close"].firstMatch)
        tap(media)
        tap(app.buttons["Jellyfin"].firstMatch)
        XCTAssertTrue(app.textFields["source.server"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["setup.continue"].firstMatch.isEnabled)
        capture("Jellyfin")
        tap(app.buttons["Zurück"].firstMatch)
        tap(app.buttons["welcome.live"].firstMatch)
        let playlist = app.buttons["M3U-Playlist"].firstMatch
        XCTAssertTrue(playlist.waitForExistence(timeout: 10))
        capture("Live formats")
        tap(playlist)
        tap(app.buttons["Zurück"].firstMatch)
        for action in [privacy, app.buttons["welcome.files"].firstMatch, app.buttons["welcome.settings"].firstMatch] {
            tap(action)
            tap(app.buttons["Fertig"].firstMatch)
            XCTAssertTrue(media.wait(for: \.isHittable, toEqual: true, timeout: 10))
        }
    }

    func testListening() throws {
        try exercise(german: true)
    }

    func testEnglishListening() throws {
        try exercise(german: false)
    }

    private func exercise(german: Bool) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-setup.hasConnectedSource", "NO", "-AppleLanguages", german ? "(en)" : "(de)",
                               "-language.interface", german ? "de" : "en"]
        app.launch()
        let library = german ? "Mediathek" : "Library"
        let sources = german ? "Quellen" : "Sources"
        func button(_ name: String) -> XCUIElement { app.buttons["listening." + name].firstMatch }
        let media = app.buttons["welcome.media"].firstMatch
        XCTAssertTrue(media.waitForExistence(timeout: 45))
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
        address.typeText("http://127.0.0.1:18796")
        let user = app.textFields["listening.username"].firstMatch
        tap(user)
        user.typeText("Alex")
        let password = app.secureTextFields["listening.password"].firstMatch
        tap(password)
        password.typeText("listen\n")
        XCTAssertTrue(button("http").waitForExistence(timeout: 20))
        capture("HTTP")
        tap(button("http"))
        XCTAssertTrue(button("enable").wait(for: \.isHittable, toEqual: true, timeout: 35))
        capture("Enable")
        tap(button("enable"))
        XCTAssertTrue(button("play").wait(for: \.isHittable, toEqual: true, timeout: 30))
        capture("Library")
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
        tap(app.navigationBars[library].buttons[sources].firstMatch)
        tap(button("source"))
        let visibility = app.switches["listening.visibility"].firstMatch
        XCTAssertTrue(visibility.waitForExistence(timeout: 15))
        visibility.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let hidden = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '0'"), object: visibility)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 10), .completed)
        capture("Hidden")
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
    }
}
#endif
