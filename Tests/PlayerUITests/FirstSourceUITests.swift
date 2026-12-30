// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

/// Verify the grouped source picker on a fresh simulator without a connected library.
@MainActor
final class FirstSourceUITests: XCTestCase {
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
        firstSource(german: true)
    }

    func testEnglishFirstSource() throws {
        firstSource(german: false)
    }

    private func firstSource(german: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-setup.hasConnectedSource", "NO", "-AppleLanguages", german ? "(en)" : "(de)",
            "-language.interface", german ? "de" : "en",
        ]
        app.launch()
        let media = app.buttons["welcome.media"].firstMatch
        let live = app.buttons["welcome.live"].firstMatch
        let files = app.buttons["welcome.files"].firstMatch
        let settings = app.buttons["welcome.settings"].firstMatch
        let privacy = app.buttons["privacy.open"].firstMatch
        let back = app.buttons[german ? "Zurück" : "Back"].firstMatch
        let done = app.buttons[german ? "Fertig" : "Done"].firstMatch
        let prompt = app.staticTexts["welcome.introduction"].firstMatch
        XCTAssertTrue(prompt.waitForExistence(timeout: 45))
        XCTAssertEqual(prompt.label, german ? "Wähle deine erste Quelle." : "Choose your first source.")
        XCTAssertTrue(media.exists && live.exists && files.exists && settings.exists && privacy.exists)
        XCTAssertLessThan(media.frame.midY, live.frame.midY)
        XCTAssertLessThan(live.frame.midY, files.frame.midY)
        XCTAssertTrue(files.label.contains(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"), files.label)
        XCTAssertEqual(privacy.label, german ? "Datenschutz" : "Privacy")
        XCTAssertFalse(app.buttons["Audiobookshelf"].exists)
        XCTAssertFalse(app.buttons["welcome.Jellyfin"].exists)
        capture("First source")
        if UIDevice.current.userInterfaceIdiom == .pad {
            func waitForLayout(_ condition: () -> Bool) -> Bool {
                for _ in 0..<40 {
                    if condition() { return true }
                    Thread.sleep(forTimeInterval: 0.25)
                }
                return condition()
            }
            let window = app.windows.firstMatch
            let mark = app.images["welcome.mark"].firstMatch
            XCTAssertTrue(mark.waitForExistence(timeout: 5))
            XCTAssertEqual(mark.label, "Kater")
            let portraitWidth = window.frame.width
            let panelHeight = max(220, min(portraitWidth * 0.58, window.frame.height * 0.38))
            XCTAssertEqual(mark.frame.midX, window.frame.midX, accuracy: 1)
            XCTAssertEqual(mark.frame.midY, window.frame.minY + panelHeight / 2, accuracy: 1)
            defer { XCUIDevice.shared.orientation = .portrait }
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(waitForLayout { window.frame.width > portraitWidth + 100 })
            XCTAssertTrue(waitForLayout { media.frame.midX > window.frame.midX })
            XCTAssertTrue(waitForLayout { abs(mark.frame.midY - window.frame.midY) <= 1 })
            XCTAssertEqual(mark.frame.midX, window.frame.minX + window.frame.width * 0.24, accuracy: 1)
            capture("Landscape source choices")
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(waitForLayout { abs(window.frame.width - portraitWidth) < 1 })
        }

        // Large accessibility sizes can place the next row below the visible area.
        func reveal(_ button: XCUIElement) {
            for _ in 0..<5 {
                if button.exists && button.isHittable { break }
                if button.exists && button.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
            }
            tap(button)
        }
        func returnToSetup(_ action: XCUIElement) {
            tap(action)
            XCTAssertTrue(settings.wait(for: \.isHittable, toEqual: true, timeout: 10))
        }

        tap(settings)
        let language = german ? "Sprache" : "Language"
        let settingsTitle = german ? "Einstellungen" : "Settings"
        XCTAssertTrue(app.navigationBars[settingsTitle].firstMatch.waitForExistence(timeout: 10))
        reveal(app.buttons[language].firstMatch)
        let bar = app.navigationBars[language].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 10))
        capture("Language before connecting")
        tap(bar.buttons.firstMatch)
        returnToSetup(done)

        reveal(media)
        let jellyfin = app.buttons["Jellyfin"].firstMatch
        XCTAssertTrue(jellyfin.waitForExistence(timeout: 10))
        capture("Media servers")
        tap(jellyfin)
        let address = app.textFields["source.server"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["setup.continue"].firstMatch.isEnabled)
        capture("Jellyfin")
        tap(address)
        address.typeText("example.invalid\n")
        let error = german ? "Prüfe die vollständige HTTP- oder HTTPS-Adresse." : "Check the full HTTP or HTTPS address."
        XCTAssertTrue(app.staticTexts[error].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.secureTextFields["source.password"].exists)
        capture("Invalid address")
        returnToSetup(back)

        // Check the destinations without requesting any pairing codes or supplying credentials.
        for (name, field) in [
            ("Emby", app.buttons[german ? "Emby Connect verwenden" : "Use Emby Connect"]),
            ("Plex", app.buttons[german ? "Plex-Code abrufen" : "Get Plex Code"]),
            ("Audiobookshelf", app.textFields["listening.address"]),
        ] {
            reveal(media)
            tap(app.buttons[name].firstMatch)
            if name == "Plex" {
                // Large text can push the pairing button below the loaded form rows.
                XCTAssertTrue(app.navigationBars["Plex"].firstMatch.waitForExistence(timeout: 10))
                for _ in 0..<4 {
                    if field.firstMatch.exists && field.firstMatch.isHittable { break }
                    app.swipeUp()
                }
                XCTAssertTrue(field.firstMatch.isHittable)
            }
            XCTAssertTrue(field.firstMatch.waitForExistence(timeout: 10), name)
            capture(name)
            returnToSetup(name == "Audiobookshelf" ? app.buttons["listening.close"].firstMatch : back)
        }

        reveal(live)
        let playlist = app.buttons[german ? "M3U-Playlist" : "M3U playlist"].firstMatch
        XCTAssertTrue(playlist.waitForExistence(timeout: 10))
        capture("Live formats")
        tap(playlist)
        XCTAssertTrue(app.secureTextFields[german ? "Playlist-URL" : "Playlist URL"].firstMatch.waitForExistence(timeout: 10))
        capture("M3U")
        returnToSetup(back)
        reveal(live)
        tap(app.buttons["Xtream Codes"].firstMatch)
        XCTAssertTrue(app.secureTextFields["source.password"].firstMatch.waitForExistence(timeout: 10))
        capture("Xtream Codes")
        returnToSetup(back)
        for (action, title) in [(files, german ? "Dateien" : "Files"),
                                (privacy, german ? "Datenschutz in Kater" : "Privacy in Kater")] {
            reveal(action)
            XCTAssertTrue(app.navigationBars[title].firstMatch.waitForExistence(timeout: 10))
            capture(title)
            returnToSetup(done)
        }
    }
}
#endif
