// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

/// Run on a fresh simulator without a connected source. Never save a profile.
@MainActor
final class ProfileLanguageUITests: XCTestCase {
    func testProfileValidation() {
        continueAfterFailure = false
        checkValidation(german: false)
        checkValidation(german: true)
    }

    private func checkValidation(german: Bool) {
        let app = XCUIApplication()
        app.launchArguments = [
            "-setup.hasConnectedSource", "YES", "-AppleLanguages", german ? "(en)" : "(de)",
            "-language.interface", german ? "de" : "en",
        ]
        app.launch()
        defer { app.terminate() }

        func open(_ link: String, title: String) {
            let button = app.buttons[link].firstMatch
            for _ in 0..<6 {
                if button.exists && button.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 10), link)
            button.tap()
            XCTAssertTrue(app.navigationBars[title].firstMatch.waitForExistence(timeout: 10), title)
        }
        func back(_ title: String, to parent: String) {
            app.navigationBars[title].buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars[parent].firstMatch.waitForExistence(timeout: 10), parent)
        }

        let settings = german ? "Profile & Einstellungen" : "Profiles & Settings"
        let sources = german ? "Quellen" : "Sources"
        let profiles = german ? "Profile" : "Profiles"
        let create = german ? "Profil erstellen" : "Create Profile"
        let editor = german ? "Profil" : "Profile"
        XCTAssertTrue(app.buttons[settings].firstMatch.waitForExistence(timeout: 60))
        open(settings, title: sources)
        open(profiles, title: profiles)
        let main = app.buttons[german ? "Hauptprofil" : "Main Profile"].firstMatch
        XCTAssertTrue(main.isSelected)
        open(create, title: editor)

        let name = app.textFields.firstMatch
        let save = app.buttons[german ? "Profil sichern" : "Save Profile"].firstMatch
        XCTAssertFalse(save.isEnabled)
        name.tap()
        name.typeText(" \n")
        XCTAssertTrue(save.isEnabled)
        save.tap()
        let message = german
            ? "Verwende einen eindeutigen Namen und bei Bedarf eine PIN mit vier bis acht Ziffern."
            : "Use a unique name and an optional PIN of four to eight digits."
        let error = app.staticTexts[message].firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: 10))
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = german ? "German profile validation" : "English profile validation"
        shot.lifetime = .keepAlways
        add(shot)

        name.tap()
        name.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertFalse(save.isEnabled)
        name.typeText("Robin\n")
        XCTAssertTrue(save.isEnabled)
        back(editor, to: profiles)
        XCTAssertTrue(main.isSelected)
        XCTAssertFalse(app.buttons["Robin"].firstMatch.exists)
        open(create, title: editor)
        XCTAssertFalse(error.exists)
        XCTAssertFalse(save.isEnabled)
        back(editor, to: profiles)
        back(profiles, to: sources)
        app.navigationBars[sources].buttons[german ? "Fertig" : "Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars[sources].firstMatch.waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.buttons[settings].firstMatch.exists)
    }
}
#endif
