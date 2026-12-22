// SPDX-License-Identifier: MPL-2.0
import XCTest

#if targetEnvironment(simulator)
/// Use a fresh simulator with scripts/provider.py and generated test media.
@MainActor
final class TouchUITests: XCTestCase {
    let app = XCUIApplication()

    private func capture(_ name: String) {
        let photo = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
    }

    private func press(_ label: String) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 30), label)
        XCTAssertTrue(button.isHittable, label)
        button.tap()
    }

    func testCompactSetup() {
        continueAfterFailure = false
        app.launchArguments = ["--ipod-layout", "-AppleLanguages", "(en)", "-language.interface", "de"]
        app.launch()
        XCTAssertTrue(app.staticTexts["welcome.introduction"].waitForExistence(timeout: 45))
        for id in ["welcome.media", "welcome.live", "welcome.files", "privacy.open"] {
            let item = app.buttons[id].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 10), id)
            XCTAssertTrue(item.isHittable, id)
            XCTAssertGreaterThanOrEqual(item.frame.height, 44, id)
            XCTAssertLessThanOrEqual(item.frame.width, 320, id)
        }
        press("welcome.media")
        press("Jellyfin")
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 15))
        capture("Sign in")
        press("Abbrechen")
        press("privacy.open")
        press("Fertig")
        XCTAssertTrue(app.buttons["welcome.media"].firstMatch.waitForExistence(timeout: 10))
    }

    func testLiveReturn() {
        continueAfterFailure = false
        app.launchArguments = ["--ipod-layout", "-AppleLanguages", "(de)", "-language.interface", "en",
                               "--local-fixtures", "--muted"]
        app.launch()
        let channel = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Alpine")).firstMatch
        XCTAssertTrue(channel.waitForExistence(timeout: 55), "Start the fixture provider before running this test.")
        channel.tap()
        let reminder = app.buttons["Remind Me"].firstMatch
        XCTAssertTrue(reminder.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(reminder.frame.height, 44)
        capture("Guide")
        press("Watch Live")
        let pause = app.buttons["Pause"].firstMatch
        XCTAssertTrue(pause.waitForExistence(timeout: 45))
        capture("Player")
        pause.tap()
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        let play = app.buttons["Play"].firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        XCTAssertTrue(play.isHittable)
        XCTAssertGreaterThanOrEqual(play.frame.height, 44)
        capture("Landscape")
        XCUIDevice.shared.orientation = .portrait
        press("Play")
        press("Next Channel")
        XCTAssertTrue(app.staticTexts["City News"].firstMatch.waitForExistence(timeout: 25))
        XCTAssertTrue(pause.waitForExistence(timeout: 45))
        capture("Channel change")
        press("Close")
        XCTAssertTrue(app.buttons["Watch Live"].firstMatch.waitForExistence(timeout: 15))
        capture("Back at guide")
    }
}
#endif
