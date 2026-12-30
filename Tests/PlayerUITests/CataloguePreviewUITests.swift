// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

@MainActor
final class CataloguePreviewUITests: XCTestCase {
    func testGermanAlbumSearchAndUnknownStatus() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--catalogue-preview-fixture", "-AppleLanguages", "(en)", "-language.interface", "de"]
        app.launch()
        defer { app.terminate() }
        func tap(_ id: String) {
            let item = app.buttons[id].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 10), id)
            item.tap()
        }
        tap("preview.explore")
        tap("Code abgelaufen")
        tap("Erneut versuchen")
        tap("preview.approve")
        let field = app.textFields["preview.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Night")
        let album = app.buttons["Night Windows, Vera Finn · 2025"]
        XCTAssertTrue(album.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Red Ferry, Mara Vale · Studio"].exists)
        album.tap()
        XCTAssertTrue(app.buttons["preview.request"].waitForExistence(timeout: 5))
        tap("preview.outcome")
        tap("Status unbekannt")
        tap("preview.request")
        tap("Anfrage simulieren")
        let status = app.staticTexts["preview.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Status unbekannt")
        XCTAssertFalse(app.buttons["preview.request"].exists)
        tap("Status aktualisieren")
        XCTAssertEqual(status.label, "Wartet auf Freigabe")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, "Night")
    }

    func testExactRecording() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["--catalogue-preview-fixture", "-AppleLanguages", "(de)", "-language.interface", "en"]
        app.launch()
        defer { app.terminate() }
        func capture(_ name: String) {
            let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            item.name = name
            item.lifetime = .keepAlways
            add(item)
        }
        func tap(_ id: String) {
            let item = app.buttons[id].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 10), id)
            item.tap()
        }
        tap("preview.explore")
        tap("Access Denied")
        tap("Retry")
        tap("preview.approve")
        let studio = app.buttons["Red Ferry, Mara Vale · Studio"].firstMatch
        XCTAssertTrue(studio.waitForExistence(timeout: 5))
        capture("Catalogue")
        if !studio.isHittable { app.swipeUp() }
        studio.tap()
        tap("preview.request")
        capture("Confirm")
        tap("Cancel")
        XCTAssertFalse(app.staticTexts["preview.status"].exists)
        tap("preview.request")
        tap("Simulate Request")
        let status = app.staticTexts["preview.status"].firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Pending approval")
        XCTAssertFalse(app.buttons["preview.request"].exists)
        tap("Refresh Status")
        XCTAssertEqual(status.label, "Waiting for library scan")
        tap("Refresh Status")
        XCTAssertEqual(status.label, "Available in simulation")
        capture("Available")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Red Ferry, Mara Vale · Studio, Available in simulation"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Red Ferry, Mara Vale · Live"].exists)
    }
}
#endif
