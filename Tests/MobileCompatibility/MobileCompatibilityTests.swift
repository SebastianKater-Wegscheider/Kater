// SPDX-License-Identifier: MPL-2.0
import XCTest

#if targetEnvironment(simulator)
@MainActor
final class MobileCompatibilityTests: XCTestCase {
    private func start(compact: Bool, german: Bool = false, setup: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", german ? "(en)" : "(de)", "-language.interface", german ? "de" : "en"]
        if setup { app.launchArguments += ["-setup.hasConnectedSource", "NO"] }
        if compact { app.launchArguments.append("--compact-interface") }
        app.launch()
        return app
    }

    // Use a clean 26+ simulator. Do not clear an existing library in the test.
    func testCompactSetupAndModernReturn() {
        for german in [true, false] {
            let app = start(compact: true, german: german)
            let intro = app.staticTexts["welcome.introduction"].firstMatch
            XCTAssertTrue(intro.waitForExistence(timeout: 20))
            XCTAssertEqual(intro.label, german ? "Wähle deine erste Quelle." : "Choose your first source.")
            app.buttons["welcome.media"].firstMatch.tap()
            app.buttons["Jellyfin"].firstMatch.tap()
            XCTAssertTrue(app.textFields["touch.address"].firstMatch.waitForExistence(timeout: 8))
            app.buttons[german ? "Abbrechen" : "Cancel"].firstMatch.tap()
            XCTAssertTrue(intro.wait(for: \.isHittable, toEqual: true, timeout: 8))
            app.terminate()
        }
        let app = start(compact: false, setup: true)
        XCTAssertTrue(app.staticTexts["welcome.introduction"].firstMatch.waitForExistence(timeout: 20))
        let media = app.buttons["welcome.media"].firstMatch
        if media.exists {
            media.tap()
            app.buttons["Jellyfin"].firstMatch.tap()
        } else {
            app.buttons["welcome.Jellyfin"].firstMatch.tap()
        }
        XCTAssertTrue(app.textFields["source.server"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.textFields["touch.address"].exists)
    }

    // Run separately against the synthetic loopback playlist on a new simulator.
    func testLibraryHandoff() throws {
        guard ProcessInfo.processInfo.environment["KATER_MOBILE_FIXTURE"] == "1" else {
            throw XCTSkip("Start the local mobile fixture and select this test alone.")
        }
        let app = start(compact: true)
        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 15))
            element.tap()
        }
        tap(app.buttons["welcome.live"].firstMatch)
        tap(app.buttons["M3U playlist"].firstMatch)
        let field = app.textFields["touch.address"].firstMatch
        tap(field)
        field.typeText("http://127.0.0.1:19891/sample.m3u")
        let connect = app.buttons["Connect"].firstMatch
        if !connect.isHittable { app.swipeUp() }
        XCTAssertTrue(connect.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        if UIDevice.current.userInterfaceIdiom == .pad && app.keyboards.firstMatch.exists {
            field.typeText("\n")
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 8))
        }
        tap(connect)
        tap(app.buttons["Live TV"].firstMatch)
        let channel = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Harbour")).firstMatch
        tap(channel)
        tap(app.buttons["Watch Live"].firstMatch)
        tap(app.buttons["Pause"].firstMatch)
        tap(app.buttons["Play"].firstMatch)
        tap(app.buttons["Close"].firstMatch)
        app.terminate()

        let current = start(compact: false)
        tap(current.buttons["Live TV"].firstMatch)
        XCTAssertTrue(current.buttons["channel.Harbour"].firstMatch.waitForExistence(timeout: 10))
        current.terminate()

        let compact = start(compact: true)
        tap(compact.buttons["Live TV"].firstMatch)
        XCTAssertTrue(channel.waitForExistence(timeout: 10))
    }
}
#endif
