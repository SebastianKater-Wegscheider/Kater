// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

/// A disposable phone and a fictional lineup. Mixed search also uses scripts/music_fixture.py --personal --port 18957.
final class SavedForLaterUITests: XCTestCase {
    @MainActor func testPrivateChannel() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        continueAfterFailure = false
        let app = XCUIApplication()
        for german in [false, true] {
            app.launchArguments = ["-AppleLanguages", german ? "(en)" : "(de)",
                                   "-language.interface", german ? "de" : "en", "--lineup-fixture", "--live-tab"]
            app.launch()
            func button(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }
            func hit(_ name: String) {
                let item = button(name)
                XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 12), name)
                item.tap()
            }
            let station = button("channel.Field 1 HD")
            XCTAssertTrue(station.waitForExistence(timeout: 20))
            station.press(forDuration: 1.0)
            hit(german ? "Für später merken" : "Save for Later")
            hit(german ? "Mediathek" : "Library")
            hit("saved.open")
            let entry = app.buttons.matching(NSPredicate(
                format: "identifier == 'saved.item' AND label CONTAINS 'Field 1 HD'")).firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 10))
            XCTAssertTrue(entry.label.contains("Field 1 HD"))
            hit("saved.remove")
            let cancel = german ? "Abbrechen" : "Cancel"
            if app.otherElements["PopoverDismissRegion"].firstMatch.waitForExistence(timeout: 2) {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap()
            } else {
                hit(cancel)
            }
            XCTAssertTrue(entry.exists)
            hit("saved.remove")
            hit(german ? "Entfernen" : "Remove")
            XCTAssertTrue(entry.waitForNonExistence(timeout: 8))
            app.terminate()
        }
    }

    @MainActor private func requirePersonalLibrary() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let fixture = URL(string: "http://127.0.0.1:18957/fixture/personal")!
        let result = try? await URLSession.shared.data(from: fixture)
        try XCTSkipUnless(result?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        continueAfterFailure = false
    }

    @MainActor func testDiscoveryRows() async throws {
        try await requirePersonalLibrary()
        let app = XCUIApplication()
        for empty in [true, false] {
            app.launchArguments = ["-AppleLanguages", "(en)", "-language.interface", "de", "--lineup-fixture",
                                   "--mixed-home-fixture", "--library-additions"]
            if empty { app.launchArguments.append("--empty-additions") }
            app.launch()
            let search = app.buttons["Suche"].firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 15))
            search.tap()
            for name in ["Continue", "Fortfahren"] where app.buttons[name].firstMatch.exists {
                app.buttons[name].firstMatch.tap()
            }
            XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 8))
            XCTAssertTrue(app.staticTexts["Zuletzt hinzugefügt"].firstMatch.waitForExistence(timeout: 8))
            for heading in ["Neue Hörbücher", "Als Nächstes"] {
                let item = app.staticTexts[heading].firstMatch
                if empty { XCTAssertFalse(item.exists, heading) }
                else { XCTAssertTrue(item.waitForExistence(timeout: 6), heading) }
            }
            app.terminate()
        }
    }

    @MainActor func testMixedSaves() async throws {
        try await requirePersonalLibrary()
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(de)", "-language.interface", "en", "--lineup-fixture",
                               "--mixed-home-fixture", "--library-additions", "--mixed-artwork"]
        app.launch()
        func hit(_ name: String) {
            let item = app.buttons[name].firstMatch
            XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 15), name)
            item.tap()
        }
        let title = "Harbour Lights"
        func openFirst() {
            let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
            XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 8))
            item.tap()
        }
        func back() { app.navigationBars.buttons.firstMatch.tap() }
        hit("Search")
        for name in ["Continue", "Fortfahren"] where app.buttons[name].firstMatch.exists { hit(name) }
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText(title + "\n")
        XCTAssertTrue(app.staticTexts["Movies"].firstMatch.waitForExistence(timeout: 8))
        hit("search.scope")
        hit("Movies")
        XCTAssertTrue(app.buttons["search.reset"].firstMatch.waitForExistence(timeout: 6))
        hit(title)
        hit("title.more")
        hit("Save for Later")
        back()
        hit("search.scope")
        hit("Audiobooks")
        XCTAssertTrue(app.staticTexts["Audiobooks"].firstMatch.waitForExistence(timeout: 8))
        openFirst()
        hit("saved.toggle")
        back()
        XCTAssertEqual(field.value as? String, title)
        // Clearing the field reveals Discover. The Library segment here is the
        // catalogue selector, separate from the Library tab.
        field.tap()
        let clear = field.buttons.firstMatch
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        hit("saved.open")
        let book = app.buttons.matching(NSPredicate(format: "identifier == 'saved.item' AND label CONTAINS 'Audiobook'")).firstMatch
        let movie = app.buttons.matching(NSPredicate(format: "identifier == 'saved.item' AND label CONTAINS 'Movie'")).firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 8))
        XCTAssertTrue(movie.exists)
        XCTAssertTrue(book.label.contains(title) && movie.label.contains(title))
        book.tap()
        XCTAssertTrue(app.buttons["listening.play"].firstMatch.waitForExistence(timeout: 8))
        back()
        hit("saved.remove")
        hit("Remove")
        XCTAssertTrue(book.waitForNonExistence(timeout: 8))
        XCTAssertTrue(movie.waitForExistence(timeout: 8))
        movie.tap()
        XCTAssertTrue(app.buttons["title.more"].firstMatch.waitForExistence(timeout: 8))
        back()
        hit("saved.remove")
        hit("Remove")
        XCTAssertTrue(movie.waitForNonExistence(timeout: 8))
        back()
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText(title + "\n")
        XCTAssertTrue(app.staticTexts["Audiobooks"].firstMatch.waitForExistence(timeout: 8))
        openFirst()
        XCTAssertTrue(app.buttons["listening.play"].firstMatch.waitForExistence(timeout: 8))
    }
}
#endif
