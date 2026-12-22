// SPDX-License-Identifier: MPL-2.0
import XCTest

#if targetEnvironment(simulator)
/// Use a fresh simulator with scripts/provider.py and generated test media.
@MainActor
class TouchTestCase: XCTestCase {
    let app = XCUIApplication()

    func capture(_ name: String) {
        let photo = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        photo.name = name
        photo.lifetime = .keepAlways
        add(photo)
    }

    func press(_ label: String) {
        let button = app.buttons[label].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 30), label)
        XCTAssertTrue(button.isHittable, label)
        button.tap()
    }

    func tab(_ title: String) {
        let control = app.tabBars.buttons[title].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 45), title)
        control.tap()
    }

    func back() {
        let button = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
    }

    func firstButton(_ prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }
}

final class TouchUITests: TouchTestCase {
    func testCompactSettings() {
        continueAfterFailure = false
        app.launchArguments = ["--ipod-layout", "-AppleLanguages", "(de)", "-language.interface", "en"]
        app.launch()
        press("welcome.settings")
        press("touch.playback")
        XCTAssertTrue(app.switches["settings.autoplay"].firstMatch.waitForExistence(timeout: 20))
        capture("Playback preferences")
        press("Audio & Subtitles")
        XCTAssertTrue(app.staticTexts["Audio & Subtitles"].firstMatch.waitForExistence(timeout: 10))
        app.swipeUp()
        capture("Subtitle style")
        back()
        back()
        press("touch.browse")
        XCTAssertTrue(app.switches["settings.hideSpoilers"].firstMatch.waitForExistence(timeout: 10))
        capture("Browse preferences")
        back()
        press("touch.trakt")
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Get Trakt Code"].firstMatch.isEnabled)
        capture("Trakt")
        back()
        back()
        XCTAssertTrue(app.buttons["welcome.media"].firstMatch.waitForExistence(timeout: 10))
    }

    func testLargeLineup() {
        continueAfterFailure = false
        app.launchArguments = ["--ipod-layout", "--lineup-fixture", "-AppleLanguages", "(de)", "-language.interface", "en"]
        app.launch()
        tab("Live TV")
        press("touch.groups")
        press("live.manage")
        let original = app.switches["live.original"].firstMatch
        XCTAssertTrue(original.waitForExistence(timeout: 20))
        capture("Channel management")
        // SwiftUI reports the full labelled row as a switch on some runtimes.
        let initial = original.value as? String
        XCTAssertNotNil(initial)
        for state in [initial == "1" ? "0" : "1", initial ?? ""] {
            original.coordinate(withNormalizedOffset: CGVector(dx: 1 - 25 / original.frame.width, dy: 0.5)).tap()
            let changed = NSPredicate(format: "value == %@", state)
            expectation(for: changed, evaluatedWith: original)
            waitForExpectations(timeout: 15)
        }
        press("Done")
        press("live.shortcut.")
        XCTAssertTrue(app.buttons["touch.groups"].firstMatch.waitForExistence(timeout: 15))
        capture("All channels")
        tab("Search")
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("qnoresultszz")
        XCTAssertTrue(app.buttons["Clear search"].firstMatch.waitForExistence(timeout: 15))
        press("Clear search")
        XCTAssertTrue(app.staticTexts["Search your library"].firstMatch.waitForExistence(timeout: 10))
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
        press("touch.options")
        press("Lock Controls")
        press("Unlock Controls")
        press("touch.options")
        press("Playback Info")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "AVPlayer")).firstMatch.waitForExistence(timeout: 15))
        capture("Playback info")
        press("Done")
        press("touch.options")
        press("Channels")
        XCTAssertTrue(app.switches["Favourites only"].firstMatch.waitForExistence(timeout: 15))
        capture("Channel switcher")
        press("Done")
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
        press("touch.options")
        press("Last Channel")
        XCTAssertTrue(app.staticTexts["Alpine"].firstMatch.waitForExistence(timeout: 20))
        press("Close")
        XCTAssertTrue(app.buttons["Watch Live"].firstMatch.waitForExistence(timeout: 15))
        capture("Back at guide")
    }
}

#if KATER_PROVIDER_TESTS
/// Run explicitly on a fresh simulator with scripts/jellyfin.sh,
/// scripts/seed-jellyfin.py and scripts/audiobookshelf-fixture.py.
final class TouchProviderTests: TouchTestCase {
    func testMovieAndQueue() {
        continueAfterFailure = false
        app.launchArguments = ["--ipod-layout", "--local-fixtures", "--jellyfin-only", "--muted",
                               "-AppleLanguages", "(de)", "-language.interface", "en"]
        app.launch()
        tab("Library")
        press("touch.movies")
        let film = firstButton("Alpine Light")
        XCTAssertTrue(film.waitForExistence(timeout: 45))
        capture("Movies")
        film.tap()
        press("title.more")
        press("Add to Queue")
        back()
        back()
        press("queue.open")
        capture("Queue")
        press("Clear Queue")
        press("Cancel")
        XCTAssertTrue(app.buttons["Clear Queue"].firstMatch.waitForExistence(timeout: 10))
        let queued = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Alpine Light")).firstMatch
        XCTAssertTrue(queued.waitForExistence(timeout: 10))
        queued.tap()
        press("Pause")
        capture("Movie paused")
        press("Play")
        press("Close")
        XCTAssertTrue(app.buttons["touch.movies"].firstMatch.waitForExistence(timeout: 20))
    }

    func testListeningChapters() {
        continueAfterFailure = false
        app.launchArguments = ["--ipod-layout", "-AppleLanguages", "(de)", "-language.interface", "en"]
        app.launch()
        press("welcome.media")
        press("Audiobookshelf")
        for (field, text) in [(app.textFields["touch.address"], "http://127.0.0.1:18796"),
                              (app.textFields["touch.user"], "Alex"),
                              (app.secureTextFields["touch.password"], "listen")] {
            XCTAssertTrue(field.waitForExistence(timeout: 15))
            field.tap()
            field.typeText(text)
        }
        press("Connect")
        let book = firstButton("Die letzte Fähre")
        XCTAssertTrue(book.waitForExistence(timeout: 45))
        book.tap()
        let chapter = firstButton("Nebelbank")
        XCTAssertTrue(chapter.waitForExistence(timeout: 15))
        capture("Chapters")
        chapter.tap()
        press("Pause")
        capture("Listening")
        press("Minimise")
        XCTAssertTrue(app.buttons["Play"].firstMatch.waitForExistence(timeout: 20))
    }
}
#endif
#endif
