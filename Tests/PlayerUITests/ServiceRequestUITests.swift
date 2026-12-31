// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

/// Use a fresh iPhone simulator for each test. Start scripts/request_fixture.py
/// with its defaults. The two accounts can share one server run. Restart the
/// server to repeat a request. No saved library or service account is needed.
final class ServiceRequestUITests: XCTestCase {
    @MainActor func testSeerrSeason() async throws {
        try await exercise(book: false)
    }

    @MainActor func testReadMeABookEdition() async throws {
        try await exercise(book: true)
    }

    @MainActor private func exercise(book: Bool) async throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let base = "http://127.0.0.1:19801"
        let check = try? await URLSession.shared.data(from: URL(string: base + "/fixture/ready")!)
        let marker = check.flatMap { try? JSONDecoder().decode([String: String].self, from: $0.0) }
        try XCTSkipUnless(marker?["fixture"] == "Kater fictional requests", "Start scripts/request_fixture.py")
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-setup.hasConnectedSource", "NO", "-AppleLanguages", "(de)", "-language.interface", "en"]
        app.launch()

        func button(_ id: String) -> XCUIElement { app.buttons[id].firstMatch }
        func tap(_ element: XCUIElement) {
            guard element.waitForExistence(timeout: 12) else {
                capture("Missing")
                XCTFail("Missing element " + String(describing: element))
                return
            }
            for _ in 0..<4 where !element.isHittable { app.swipeUp() }
            guard element.wait(for: \.isHittable, toEqual: true, timeout: 5) else {
                capture("Obscured")
                XCTFail("Obscured element " + String(describing: element))
                return
            }
            element.tap()
        }
        func enter(_ id: String, _ value: String, secure: Bool = false) {
            let field = secure ? app.secureTextFields[id].firstMatch : app.textFields[id].firstMatch
            tap(field)
            field.typeText(value)
        }
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }

        try XCTSkipUnless(button("welcome.media").waitForExistence(timeout: 20), "Use a fresh simulator")
        tap(button("welcome.media"))
        tap(button(book ? "Audiobookshelf" : "Jellyfin"))
        if book {
            enter("listening.address", base + "/books\n")
            app.textFields["listening.username"].firstMatch.typeText("demo\n")
            app.secureTextFields["listening.password"].firstMatch.typeText("demo\n")
            tap(button("listening.http"))
            tap(button("listening.enable"))
        } else {
            enter("source.server", base + "/jellyfin\n")
            enter("Username", "demo\n")
            enter("source.password", "demo\n", secure: true)
            tap(button("Connect"))
        }
        tap(button("browse.sources"))
        if !button("request.services").waitForExistence(timeout: 3) {
            let sources = app.collectionViews.buttons["Sources"].firstMatch
            if sources.waitForExistence(timeout: 2) {
                tap(sources)
            } else {
                tap(app.cells.containing(.staticText, identifier: "Sources").firstMatch)
            }
        }
        capture("Sources")
        tap(button("request.services"))
        let service = button(book ? "request.connect.books" : "request.connect.seerr")
        tap(service)
        enter("request.server", base + (book ? "/rmab\n" : "/seerr\n"))
        if !book { enter("request.username", "demo@example.invalid\n") }
        enter("request.secret", book ? "rmab_demo\n" : "demo\n", secure: true)
        tap(button("request.validate"))
        tap(button("request.save"))
        capture("Paired")
        tap(service)
        let title = book ? "The Glass Ferry II" : "Night Pier"
        enter("request.query", title)
        tap(button("request.search"))
        let hit = button("request.item.0")
        XCTAssertTrue(hit.waitForExistence(timeout: 10))
        XCTAssertTrue(hit.label.contains(title))
        tap(hit)
        if !book { tap(button("request.season.2")) }
        capture("Selected scope")
        tap(button("request.review"))
        let confirm = app.alerts.buttons["Request"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 10))
        capture("Confirm one request")
        tap(confirm)
        let refresh = button("request.refresh")
        XCTAssertTrue(refresh.waitForExistence(timeout: 10))
        let play = button("request.play.0")
        XCTAssertFalse(play.isHittable)
        capture("Submitted")
        // Refresh explicitly as the service completes and the library catches up.
        for _ in 0..<10 where !play.isHittable {
            try await Task.sleep(for: .seconds(2))
            tap(refresh)
        }
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        if !book {
            let other = button("request.play.1")
            XCTAssertTrue(other.waitForExistence(timeout: 10))
            XCTAssertTrue(play.label.contains("Beacon"))
            XCTAssertTrue(other.label.contains("Low Tide"))
        }
        capture("Available")
        tap(play)
        let toggle = button(book ? "listening.toggle" : "playback.toggle")
        XCTAssertTrue(toggle.waitForExistence(timeout: 20))
        capture("Playback")
        tap(toggle)
    }
}
#endif
