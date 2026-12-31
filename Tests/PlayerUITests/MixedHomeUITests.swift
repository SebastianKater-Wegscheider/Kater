// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

/// A dedicated simulator with scripts/music_fixture.py --personal --port 18957.
/// The local video, book and live station examples are for navigation only.
final class MixedHomeUITests: XCTestCase {
    @MainActor func testEnglish() async throws { try await checkHome(de: false) }
    @MainActor func testGerman() async throws { try await checkHome(de: true) }

    @MainActor func testEmptyMusic() async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        try await checkHome(de: true, empty: true)
    }

    @MainActor private func checkHome(de: Bool, empty: Bool = false) async throws {
        let address = URL(string: "http://127.0.0.1:18957/fixture/personal")!
        let result = try? await URLSession.shared.data(from: address)
        try XCTSkipUnless(result?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        continueAfterFailure = false
        let app = XCUIApplication()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app.launchArguments = ["-AppleLanguages", de ? "(en)" : "(de)", "-language.interface", de ? "de" : "en",
                               "--lineup-fixture", "--mixed-home-fixture"]
        if empty { app.launchArguments.append("--empty-mixed-music") }
        app.launch()
        func snap(_ name: String) {
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let home = de ? "Startseite" : "Home"
        let watch = pad ? (de ? "Ansehen" : "Watch") : (de ? "Mediathek" : "Library")
        let listen = pad ? (de ? "Anhören" : "Listen") : (de ? "Musik" : "Music")
        let search = de ? "Suche" : "Search"
        let discover = de ? "Entdecken" : "Discover"
        func select(_ title: String) {
            let button = app.buttons[title].firstMatch
            if !button.exists && pad {
                let pages = title == home ? ["Previous Page", "Vorherige Seite"] : ["Next Page", "Nächste Seite"]
                for name in pages where app.buttons[name].firstMatch.exists { app.buttons[name].firstMatch.tap() }
            }
            XCTAssertTrue(button.waitForExistence(timeout: 6), title)
            button.tap()
            sleep(1)
            snap(title)
        }
        let film = app.staticTexts["Blue Line"].firstMatch
        let book = app.buttons["home.continueListening"].firstMatch
        XCTAssertTrue(book.waitForExistence(timeout: 14))
        XCTAssertTrue(film.waitForExistence(timeout: 6))
        XCTAssertLessThan(film.frame.maxY, book.frame.minY)
        let albums = app.staticTexts[de ? "Zuletzt hinzugefügt" : "Recently Added"].firstMatch
        if empty {
            let upNext = app.staticTexts["Als Nächstes"].firstMatch
            XCTAssertTrue(upNext.waitForExistence(timeout: 8))
            XCTAssertFalse(albums.exists)
            XCTAssertLessThan(upNext.frame.minY - book.frame.maxY, 50)
            XCTAssertGreaterThan(upNext.frame.minY - book.frame.maxY, 18)
            let heading = app.staticTexts["Weiterhören"].firstMatch
            XCTAssertLessThan(heading.frame.minY - film.frame.maxY, 85)
        } else if !pad {
            XCTAssertTrue(albums.waitForExistence(timeout: 8))
            XCTAssertLessThan(book.frame.maxY, albums.frame.minY)
            XCTAssertFalse(app.buttons[discover].exists)
        }
        sleep(1)
        snap("Mixed")
        app.swipeUp()
        sleep(1)
        snap("Shelves")
        select(watch)
        if !pad {
            XCTAssertTrue(app.buttons[de ? "Hörbücher" : "Audiobooks"].firstMatch.exists)
            let header = app.navigationBars[watch].firstMatch.frame
            select(de ? "Live-TV" : "Live TV")
            let liveHeader = app.navigationBars[de ? "Live-TV" : "Live TV"].firstMatch.frame
            XCTAssertGreaterThan(header.height, 0)
            XCTAssertEqual(header.maxY, liveHeader.maxY, accuracy: 3)
            let guide = app.buttons["guide.open"].firstMatch
            XCTAssertTrue(guide.waitForExistence(timeout: 5))
            guide.tap()
            let close = app.buttons["guide.close"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 6))
            snap("Guide")
            close.tap()
            XCTAssertTrue(guide.waitForExistence(timeout: 5))
        }
        select(listen)
        if empty {
            XCTAssertTrue(app.staticTexts["Hier erscheinen die Alben aus deiner Mediathek."].waitForExistence(timeout: 6))
            XCTAssertTrue(app.buttons["catalogue.explore"].exists)
            select(home)
            return
        }
        XCTAssertTrue(app.staticTexts["Harbour Lights (Live in Oslo)"].firstMatch.waitForExistence(timeout: 6))
        if pad { select(discover) }
        select(search)
        if !pad {
            for name in ["Continue", "Fortfahren"] where app.buttons[name].firstMatch.exists {
                app.buttons[name].firstMatch.tap()
            }
            XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 6))
            XCTAssertTrue(app.segmentedControls["catalogue.scope"].exists)
            for name in ["Close", "Schließen"] where app.buttons[name].firstMatch.exists {
                app.buttons[name].firstMatch.tap()
            }
            XCTAssertTrue(app.buttons[listen].firstMatch.waitForExistence(timeout: 5))
            snap("Returned")
        }
        select(home)
        XCTAssertTrue(book.waitForExistence(timeout: 5))
    }
}
#endif
