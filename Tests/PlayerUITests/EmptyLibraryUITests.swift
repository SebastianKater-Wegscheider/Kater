// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

@MainActor
final class EmptyLibraryUITests: XCTestCase {
    func testEmptyLibrary() {
        continueAfterFailure = false
        checkEmptyLibrary(german: false)
        checkEmptyLibrary(german: true)
    }

    private func checkEmptyLibrary(german: Bool) {
        let app = XCUIApplication()
        app.launchArguments = [
            "-setup.hasConnectedSource", "YES", "-AppleLanguages", german ? "(en)" : "(de)",
            "-language.interface", german ? "de" : "en",
        ]
        app.launch()
        defer { app.terminate() }
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = (german ? "DE " : "EN ") + name
            shot.lifetime = .keepAlways
            add(shot)
        }
        func tap(_ name: String) {
            let button = app.buttons[name].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 12), name)
            for _ in 0..<6 where !button.isHittable {
                if button.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
            }
            XCTAssertTrue(button.isHittable, name)
            button.tap()
        }
        let title = app.staticTexts["empty.title"].firstMatch
        let gear = german ? "Profile & Einstellungen" : "Profiles & Settings"
        let files = german ? "Dateien & Ordner" : "Files & Folders"
        let sources = german ? "Quellen" : "Sources"
        let done = german ? "Fertig" : "Done"
        let back = german ? "Zurück" : "Back"
        let list = german ? "M3U-Playlist" : "M3U playlist"
        XCTAssertTrue(title.waitForExistence(timeout: 60))
        XCTAssertEqual(title.label, german ? "Keine Quellen verbunden" : "No sources connected")
        XCTAssertTrue(app.buttons[gear].firstMatch.isHittable)
        XCTAssertFalse(app.buttons["Jellyfin"].exists)
        XCTAssertFalse(app.staticTexts["welcome.introduction"].exists)
        capture("Returning profile")
        tap(files)
        XCTAssertTrue(app.navigationBars[german ? "Dateien" : "Files"].firstMatch.waitForExistence(timeout: 12))
        tap(done)
        tap(gear)
        let settings = german ? "Einstellungen" : "Settings"
        XCTAssertTrue(app.navigationBars[settings].firstMatch.waitForExistence(timeout: 12))
        for page in [german ? "Profile" : "Profiles", german ? "Sprache" : "Language"] {
            tap(page)
            let bar = app.navigationBars[page].firstMatch
            XCTAssertTrue(bar.waitForExistence(timeout: 12))
            bar.buttons.firstMatch.tap()
            XCTAssertTrue(bar.waitForNonExistence(timeout: 10))
        }
        tap(done)
        tap("empty.add")
        // The system menu loads rows as they enter the viewport at large text sizes.
        func revealProvider(_ name: String, returning: Bool = false) {
            let item = app.buttons[name].firstMatch
            for _ in 0..<8 {
                if item.exists && item.isHittable { return }
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45))
                start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: returning ? 160 : -160)),
                            withVelocity: .slow, thenHoldForDuration: 0.1)
            }
            XCTAssertTrue(item.exists && item.isHittable, name)
        }
        XCTAssertTrue(app.buttons["Jellyfin"].firstMatch.waitForExistence(timeout: 10))
        capture("Available sources")
        for provider in ["Jellyfin", "Emby", "Plex", "Audiobookshelf", list, "Xtream Codes"] {
            revealProvider(provider)
        }
        revealProvider("Jellyfin", returning: true)
        tap("Jellyfin")
        XCTAssertTrue(app.textFields["source.server"].firstMatch.waitForExistence(timeout: 12))
        XCTAssertFalse(app.buttons["setup.continue"].exists)
        let password = app.secureTextFields["source.password"].firstMatch
        for _ in 0..<4 where !password.exists { app.swipeUp() }
        XCTAssertTrue(password.exists)
        capture("Returning server form")
        tap(back)
        XCTAssertTrue(app.navigationBars[sources].firstMatch.waitForExistence(timeout: 12))
        tap(done)
        tap("empty.add")
        revealProvider("Audiobookshelf")
        tap("Audiobookshelf")
        XCTAssertTrue(app.textFields["listening.address"].firstMatch.waitForExistence(timeout: 12))
        tap("listening.close")
        tap("empty.add")
        revealProvider(list)
        tap(list)
        XCTAssertTrue(app.secureTextFields[german ? "Playlist-URL" : "Playlist URL"].firstMatch.waitForExistence(timeout: 12))
        tap(back)
        XCTAssertTrue(app.navigationBars[sources].firstMatch.waitForExistence(timeout: 12))
        tap(done)
        XCTAssertTrue(title.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons[gear].firstMatch.isHittable)
    }
}
#endif
