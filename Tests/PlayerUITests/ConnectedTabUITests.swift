// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

/// A fresh, playlist-only simulator. Never play or refresh the synthetic channels.
@MainActor
final class ConnectedTabUITests: XCTestCase {
    func testConnectedTabs() async throws {
        continueAfterFailure = false
        try await checkTabs(german: false)
        try await checkTabs(german: true)
    }

    private func checkTabs(german: Bool) async throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "--lineup-fixture", "-AppleLanguages", german ? "(en)" : "(de)",
            "-language.interface", german ? "de" : "en",
        ]
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app.launch()
        defer {
            if pad { XCUIDevice.shared.orientation = .portrait }
            app.terminate()
        }

        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = (german ? "German " : "English ") + name
            shot.lifetime = .keepAlways
            add(shot)
        }
        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 12), element.description)
            element.tap()
        }
        let home = german ? "Startseite" : "Home"
        let library = german ? "Mediathek" : "Library"
        let live = german ? "Live-TV" : "Live TV"
        let search = german ? "Suche" : "Search"
        let sources = german ? "Quellen" : "Sources"
        let language = german ? "Sprache" : "Language"
        let done = german ? "Fertig" : "Done"
        func sourceButton(_ title: String) -> XCUIElement {
            app.navigationBars[title].buttons[sources].firstMatch
        }
        func select(_ title: String) {
            let tab = app.buttons[title].firstMatch
            tap(tab)
            XCTAssertGreaterThan(tab.frame.midY, app.frame.midY, title)
            XCTAssertTrue(sourceButton(title).wait(for: \.isHittable, toEqual: true, timeout: 12), title)
        }

        XCTAssertTrue(sourceButton(home).wait(for: \.isHittable, toEqual: true, timeout: 90))
        XCTAssertTrue(app.buttons[german ? "Quellen verwalten" : "Manage Sources"].firstMatch.exists)
        capture("Playlist Home")
        tap(sourceButton(home))
        let sourceBar = app.navigationBars[sources].firstMatch
        XCTAssertTrue(sourceBar.waitForExistence(timeout: 12))
        capture("Connected Sources")
        let preference = app.buttons[language].firstMatch
        if !preference.exists || !preference.isHittable { app.swipeUp() }
        tap(preference)
        XCTAssertTrue(app.switches["language.originals"].firstMatch.waitForExistence(timeout: 10))
        capture("Language")
        tap(app.navigationBars[language].buttons.firstMatch)
        tap(sourceBar.buttons[done].firstMatch)
        XCTAssertTrue(sourceButton(home).wait(for: \.isHittable, toEqual: true, timeout: 10))

        select(library)
        let connect = app.buttons[german ? "Jellyfin verbinden" : "Connect Jellyfin"].firstMatch
        XCTAssertTrue(connect.waitForExistence(timeout: 10))
        capture("Library without films")
        tap(app.buttons["library.downloads"].firstMatch)
        let downloads = app.navigationBars["Downloads"].firstMatch
        XCTAssertTrue(downloads.waitForExistence(timeout: 10))
        capture("Empty Downloads")
        tap(downloads.buttons.firstMatch)
        XCTAssertTrue(connect.waitForExistence(timeout: 10))

        select(live)
        let field = app.buttons["channel.Field 1 HD"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 12))
        capture("Live TV")
        if pad {
            let window = app.windows.firstMatch
            XCUIDevice.shared.orientation = .landscapeLeft
            for _ in 0..<40 {
                if window.frame.width > window.frame.height { break }
                try await Task.sleep(for: .milliseconds(250))
            }
            XCTAssertGreaterThan(window.frame.width, window.frame.height)
            XCTAssertTrue(app.textFields["live.groupSearch"].firstMatch.waitForExistence(timeout: 10))
            capture("Wide Live TV")
        }
        tap(app.buttons["guide.open"].firstMatch)
        XCTAssertTrue(app.buttons["station.Field 1 HD"].firstMatch.waitForExistence(timeout: 12))
        capture("Guide")
        tap(app.buttons["guide.close"].firstMatch)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        let picker = app.buttons["live.groups"].firstMatch
        if !pad { tap(picker) }
        let filter = app.textFields["live.groupSearch"].firstMatch
        tap(filter)
        filter.typeText("DE News\n")
        let news = app.buttons["live.group.DE| News"].firstMatch
        XCTAssertTrue(news.waitForExistence(timeout: 10))
        capture("Channel groups")
        tap(news)
        let stage = app.buttons["channel.Stage 1 HD"].firstMatch
        XCTAssertTrue(stage.waitForExistence(timeout: 10))
        capture("News selected")

        select(search)
        let query = app.searchFields.firstMatch
        XCTAssertTrue(query.waitForExistence(timeout: 10))
        capture("Search")
        tap(query)
        query.typeText("Field 3 4K\n")
        XCTAssertTrue(app.buttons["channel.Field 3 4K"].firstMatch.waitForExistence(timeout: 15))
        capture("Channel results")
        select(live)
        XCTAssertTrue(stage.waitForExistence(timeout: 10))
        XCTAssertFalse(field.exists)
        capture("Back to News")
        if !pad { tap(picker) }
        XCTAssertTrue(news.wait(for: \.isSelected, toEqual: true, timeout: 10))
        if !pad {
            let groups = german ? "Sendergruppen" : "Channel groups"
            tap(app.navigationBars[groups].buttons[done].firstMatch)
            XCTAssertTrue(stage.waitForExistence(timeout: 10))
        }
        select(home)
    }
}
#endif
