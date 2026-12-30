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
        expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: button)
        waitForExpectations(timeout: 10)
        button.tap()
    }

    func openMenu(_ id: String) {
        // A SwiftUI Menu can expose its icon and wrapper at the same frame.
        // Tap the visible centre and assert the actual menu action immediately after.
        let more = app.buttons[id].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 15))
        XCTAssertTrue(more.isEnabled)
        XCTAssertGreaterThanOrEqual(more.frame.width, 44)
        XCTAssertGreaterThanOrEqual(more.frame.height, 44)
        more.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    func tab(_ title: String) {
        let control = app.tabBars.buttons[title].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 45), title)
        // The tab bar may be in the hierarchy while the launch mark is still covering it.
        expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: control)
        waitForExpectations(timeout: 15)
        control.tap()
        expectation(for: NSPredicate(format: "selected == true"), evaluatedWith: control)
        waitForExpectations(timeout: 10)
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
        XCTAssertFalse(app.navigationBars.buttons["Zurück"].firstMatch.exists)
        back()
        back()
        press("touch.browse")
        XCTAssertTrue(app.switches["settings.hideSpoilers"].firstMatch.waitForExistence(timeout: 10))
        capture("Browse preferences")
        XCTAssertFalse(app.navigationBars.buttons["Zurück"].firstMatch.exists)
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
            original.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)).tap()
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
        press("welcome.files")
        XCTAssertTrue(app.navigationBars.buttons["Zurück"].firstMatch.waitForExistence(timeout: 10))
        back()
        press("privacy.open")
        press("Fertig")
        XCTAssertTrue(app.buttons["welcome.media"].firstMatch.waitForExistence(timeout: 10))
    }

    func testFilesAndServers() {
        continueAfterFailure = false
        app.launchArguments = ["--ipod-layout", "-AppleLanguages", "(de)", "-language.interface", "en"]
        app.launch()
        press("welcome.files")
        XCTAssertTrue(app.buttons["Choose Folder"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars.buttons["Back"].firstMatch.waitForExistence(timeout: 10))
        capture("Files")
        press("WebDAV")
        XCTAssertTrue(app.secureTextFields.firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.navigationBars.buttons["Back"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Connect"].firstMatch.isEnabled)
        back()
        press("NFS")
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.navigationBars.buttons["Back"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Connect"].firstMatch.isEnabled)
        back()
        back()
        press("welcome.live")
        press("M3U playlist")
        XCTAssertTrue(app.textFields["touch.address"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Connect"].firstMatch.isEnabled)
        press("Cancel")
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
        // Refreshing the presented menu on each tick made XCTest wait out
        // a 60-second animation timeout even when the action eventually ran.
        let clock = ContinuousClock()
        let start = clock.now
        openMenu("touch.options")
        press("Lock Controls")
        XCTAssertLessThan(clock.now - start, .seconds(45), "The live menu did not settle")
        press("Unlock Controls")
        openMenu("touch.options")
        press("Playback Info")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "AVPlayer")).firstMatch.waitForExistence(timeout: 15))
        capture("Playback info")
        press("Done")
        openMenu("touch.options")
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
        openMenu("touch.options")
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
    private func cancelConfirmation(_ prompt: XCUIElement) {
        XCTAssertTrue(prompt.waitForExistence(timeout: 10))
        let cancel = app.buttons["Cancel"].firstMatch
        if cancel.exists && cancel.isHittable {
            cancel.tap()
        } else {
            // A compact popover has no Cancel row. Tap the opposite end of the screen.
            let y = prompt.frame.midY < app.frame.midY ? 0.78 : 0.12
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: y)).tap()
        }
        XCTAssertTrue(prompt.waitForNonExistence(timeout: 10))
    }

    func testMovieAndQueue() {
        continueAfterFailure = false
        app.launchArguments = ["--ipod-layout", "--local-fixtures", "--jellyfin-only", "--muted",
                               "-AppleLanguages", "(de)", "-language.interface", "en"]
        app.launch()
        tab("Library")
        press("touch.movies")
        let film = firstButton("Alpine Light")
        XCTAssertTrue(film.waitForExistence(timeout: 45))
        expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: film)
        waitForExpectations(timeout: 10)
        capture("Movies")
        film.tap()
        XCTAssertTrue(app.buttons["title.more"].firstMatch.waitForExistence(timeout: 10))
        capture("Film detail")
        openMenu("title.more")
        press("Add to Queue")
        back()
        back()
        press("queue.open")
        press("Clear Queue")
        cancelConfirmation(app.staticTexts["Clear the play queue?"].firstMatch)
        XCTAssertTrue(app.buttons["Clear Queue"].firstMatch.waitForExistence(timeout: 10))
        let queued = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Alpine Light")).firstMatch
        XCTAssertTrue(queued.waitForExistence(timeout: 10))
        capture("Queue")
        queued.tap()
        press("Pause")
        XCTAssertTrue(app.buttons["Play"].firstMatch.waitForExistence(timeout: 10))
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
            // On the four-inch layout the keyboard can scroll the next
            // field out from under a tap. Finish editing before moving on.
            field.typeText(text + "\n")
        }
        press("Connect")
        let book = firstButton("Die letzte Fähre")
        XCTAssertTrue(book.waitForExistence(timeout: 45))
        // The system can offer to save the generated fixture password after login.
        let later = NSPredicate(format: "label IN %@", ["Später", "Not Now", "Later"])
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let prompt = app.buttons.matching(later).firstMatch
        let systemPrompt = springboard.buttons.matching(later).firstMatch
        let deferSave = prompt.waitForExistence(timeout: 4) ? prompt : systemPrompt
        if deferSave.exists {
            // The sheet can appear before it accepts the first tap.
            XCTAssertTrue(deferSave.wait(for: \.isHittable, toEqual: true, timeout: 5))
            deferSave.tap()
            if !deferSave.waitForNonExistence(timeout: 2), deferSave.isHittable {
                deferSave.tap()
            }
            XCTAssertTrue(deferSave.waitForNonExistence(timeout: 10))
        }
        XCTAssertTrue(book.wait(for: \.isHittable, toEqual: true, timeout: 10))
        book.tap()
        let download = app.buttons["book.download"].firstMatch
        XCTAssertTrue(download.waitForExistence(timeout: 30))
        XCTAssertTrue(download.label.contains("Download Audiobook"))
        XCTAssertTrue(download.label.contains(where: { $0.isNumber }))
        let chapter = firstButton("Nebelbank")
        XCTAssertTrue(chapter.waitForExistence(timeout: 15))
        capture("Chapters")
        chapter.tap()
        let expanded = app.buttons["touch.listening.toggle"].firstMatch
        expectation(for: NSPredicate(format: "label == 'Pause' AND hittable == true"), evaluatedWith: expanded)
        waitForExpectations(timeout: 30)
        expanded.tap()
        capture("Listening")
        press("Minimise")
        let mini = app.buttons["touch.mini.toggle"].firstMatch
        expectation(for: NSPredicate(format: "label == 'Play' AND hittable == true"), evaluatedWith: mini)
        waitForExpectations(timeout: 20)
        press("Stop")
        press("book.download")
        let confirmDownload = app.buttons["Download Audiobook"].firstMatch
        XCTAssertTrue(confirmDownload.waitForExistence(timeout: 10))
        capture("Transfer size")
        cancelConfirmation(confirmDownload)
        XCTAssertTrue(download.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Remove Download"].firstMatch.exists)
        press("book.download")
        press("Download Audiobook")
        let saved = app.staticTexts["book.available"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 45))
        XCTAssertTrue(saved.label.hasPrefix("Available Offline"))
        capture("Downloaded")
        press("Remove Download")
        cancelConfirmation(app.staticTexts["Remove this download from the device?"].firstMatch)
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
    }

    /// Run after testListeningChapters with the local audiobook fixture stopped.
    func testSavedBookWithoutProvider() {
        continueAfterFailure = false
        app.launchArguments = ["--ipod-layout", "-AppleLanguages", "(de)", "-language.interface", "en"]
        app.launch()
        tab("Library")
        press("Downloads")
        XCTAssertTrue(app.navigationBars.buttons["Back"].firstMatch.waitForExistence(timeout: 10))
        let book = firstButton("Die letzte Fähre")
        XCTAssertTrue(book.waitForExistence(timeout: 30))
        book.tap()
        XCTAssertTrue(app.navigationBars.buttons["Back"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["book.available"].firstMatch.waitForExistence(timeout: 15))
        capture("Offline")
        let button = app.buttons.matching(NSPredicate(format: "label IN %@", ["Resume", "Play"])).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        let expanded = app.buttons["touch.listening.toggle"].firstMatch
        expectation(for: NSPredicate(format: "label == 'Pause' AND hittable == true"), evaluatedWith: expanded)
        waitForExpectations(timeout: 35)
        expanded.tap()
        XCTAssertTrue(app.staticTexts["Nebelbank"].firstMatch.waitForExistence(timeout: 10))
        capture("Local playback")
        press("Minimise")
        let remove = app.buttons["Remove Download"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        XCTAssertFalse(remove.isEnabled)
        press("Stop")
        expectation(for: NSPredicate(format: "enabled == true"), evaluatedWith: remove)
        waitForExpectations(timeout: 15)
        press("Remove Download")
        XCTAssertTrue(app.staticTexts["Remove this download from the device?"].firstMatch.waitForExistence(timeout: 10))
        let sheet = app.sheets.buttons["Remove Download"].firstMatch
        XCTAssertTrue(sheet.waitForExistence(timeout: 10))
        sheet.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["book.available"].firstMatch.exists)
        // Removing the final NavigationLink can pop the detail automatically.
        let empty = app.staticTexts["No downloads"].firstMatch
        if !empty.waitForExistence(timeout: 5) {
            XCTAssertTrue(app.buttons["Try Again"].firstMatch.waitForExistence(timeout: 15))
            back()
        }
        XCTAssertTrue(empty.waitForExistence(timeout: 15))
        capture("Empty downloads")
        back()
        press("Audiobooks")
        XCTAssertTrue(book.wait(for: \.isHittable, toEqual: true, timeout: 15))
        book.tap()
        XCTAssertTrue(app.buttons["Try Again"].firstMatch.waitForExistence(timeout: 15))
        capture("Disconnected")
        press("Try Again")
        XCTAssertTrue(app.buttons["Try Again"].firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.staticTexts["book.available"].firstMatch.exists)
    }

    /// Run separately on a fresh simulator without saved accounts.
    func testSavedProfile() {
        continueAfterFailure = false
        app.launchArguments = ["--ipod-layout", "-AppleLanguages", "(de)", "-language.interface", "en"]
        app.launch()
        press("welcome.settings")
        press("Profiles")
        press("Add Profile")
        let name = app.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 10))
        name.tap()
        name.typeText("Marin")
        let pin = app.secureTextFields.firstMatch
        pin.tap()
        pin.typeText("1357")
        press("Save")
        let profile = firstButton("Marin")
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        capture("Profile created")
        app.terminate()
        app.launch()
        XCTAssertTrue(profile.waitForExistence(timeout: 30))
        let input = app.secureTextFields.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 10))
        input.tap()
        input.typeText("1357")
        profile.tap()
        XCTAssertTrue(app.buttons["welcome.media"].firstMatch.waitForExistence(timeout: 15))
        capture("New profile")
    }
}
#endif
#endif
