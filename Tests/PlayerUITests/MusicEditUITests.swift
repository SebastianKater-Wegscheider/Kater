// SPDX-License-Identifier: MPL-2.0
#if targetEnvironment(simulator)
import XCTest

/// Use a fresh simulator and scripts/music_fixture.py --personal --port 18952.
/// The simulator runs the production user flow. Only the server is a fixture.
final class MusicEditUITests: XCTestCase {
    @MainActor func testEnglish() async throws { try await exercise(de: false) }
    @MainActor func testGerman() async throws { try await exercise(de: true) }

    @MainActor private func exercise(de: Bool) async throws {
        let base = "http://127.0.0.1:18952"
        let check = try? await URLSession.shared.data(from: URL(string: base + "/fixture/personal")!)
        try XCTSkipUnless(check?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        let path = "/edits" + String(Int.random(in: 10000...99999))
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", de ? "(en)" : "(de)", "-language.interface", de ? "de" : "en"]
        app.launch()
        func snap(_ name: String) {
            let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            item.name = name
            item.lifetime = .keepAlways
            add(item)
        }
        func find(_ name: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ OR label == %@", name, name)).firstMatch
        }
        func hit(_ name: String) {
            let item = name == "Harbour Lights" && !find(name).exists
                ? app.buttons["Harbour Lights, Mara Vale"].firstMatch : find(name)
            if !item.waitForExistence(timeout: 8) { snap("Failed"); XCTFail("Missing " + name); return }
            #if os(tvOS)
                sleep(1)
                let cell = app.cells.containing(NSPredicate(format: "identifier == %@ OR label == %@", name, name)).firstMatch
                func focused() -> Bool {
                    if item.hasFocus || (cell.exists && cell.hasFocus) { return true }
                    if item.descendants(matching: .any).allElementsBoundByIndex.contains(where: { $0.hasFocus }) { return true }
                    if name.hasPrefix("music.more") && app.otherElements.allElementsBoundByIndex.contains(where: {
                        $0.hasFocus && item.frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
                    }) { return true }
                    if name == "Harbour Lights" && app.buttons["Harbour Lights, Mara Vale"].firstMatch.exists {
                        return app.buttons["Harbour Lights, Mara Vale"].firstMatch.hasFocus
                    }
                    return false
                }
                for _ in 0..<12 {
                    if focused() { break }
                    if name.hasPrefix("music.more") && find("music.play").exists && !find("music.play").hasFocus {
                        XCUIRemote.shared.press(.right)
                    } else { XCUIRemote.shared.press(.down) }
                }
                if !focused() { snap("Failed"); XCTFail("Focus " + name); return }
                XCUIRemote.shared.press(.select)
            #else
                item.tap()
            #endif
        }
        sleep(3)
        snap("Welcome")
        #if os(tvOS)
            try XCTSkipUnless(find(de ? "Willkommen bei Kater" : "Welcome to Kater").exists, "Use a fresh simulator")
            hit("music.connect")
            hit("music.add.droppedNeedle")
        #else
            try XCTSkipUnless(find("welcome.music").exists, "Use a fresh simulator")
            hit("welcome.music")
            hit(de ? "Navidrome" : "DroppedNeedle")
        #endif
        if find("music.server").waitForExistence(timeout: 3) {
            snap("SignIn")
            for (name, value) in [("music.server",base + path),("music.username","demo"),("music.password","demo")] {
                #if os(iOS)
                    let field = find(name)
                    field.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
                    sleep(1)
                    if name == "music.username" { snap("Entered") }
                    field.typeText(value)
                    if name != "music.password" && app.keyboards.buttons["Return"].isHittable {
                        app.keyboards.buttons["Return"].tap()
                        sleep(1)
                    }
                #else
                    hit(name)
                    find(name).typeText(value)
                #endif
                #if os(tvOS)
                    XCUIRemote.shared.press(.menu)
                #endif
            }
            hit("music.save")
        }
        sleep(3)
        #if os(tvOS)
            if app.cells.allElementsBoundByIndex.contains(where: { $0.hasFocus }) {
                XCUIRemote.shared.press(.right)
                sleep(1)
            }
        #endif
        snap("Library")
        hit("Harbour Lights")
        sleep(1)
        snap("Album")
        func options(_ position: Int) {
            hit("music.more.\(position)")
            sleep(1)
            if find("music.options").exists { hit("music.options") }
            else { hit(de ? "Titeloptionen" : "Song Options") }
            sleep(1)
        }
        options(0)
        snap("Options")
        hit("music.star")
        XCTAssertTrue(find("music.unstar").waitForExistence(timeout: 7))
        snap("Favourite")
        hit("music.addToList")
        XCTAssertTrue(find("music.newList").waitForExistence(timeout: 7))
        snap("ChooseList")
        #if os(tvOS)
            hit("After Hours")
            XCTAssertTrue(find("music.play").waitForExistence(timeout: 6))
            sleep(1)
            snap("Returned")
        #else
            hit("music.newList")
            hit("music.listName")
            find("music.listName").typeText("Morning")
            snap("Create")
            hit("music.createList")
            XCTAssertTrue(find("music.play").waitForExistence(timeout: 6))
            sleep(1)
            options(0)
            hit("music.addToList")
            hit("Morning")
            sleep(1)
            app.navigationBars.buttons.firstMatch.tap()
            sleep(1)
            if UIDevice.current.userInterfaceIdiom == .phone {
                hit(de ? "Suche" : "Search")
                for name in ["Continue", "Fortfahren"] where app.buttons[name].firstMatch.exists {
                    app.buttons[name].firstMatch.tap()
                }
            } else {
                hit(de ? "Entdecken" : "Discover")
            }
            sleep(2)
            snap("Discover")
            hit("After Hours")
            sleep(1)
            options(2)
            snap("Occurrence")
            hit("music.listUp")
            hit("music.confirmEdit")
            sleep(2)
            snap("Moved")
            options(1)
            hit("music.listRemove")
            snap("Remove")
            hit(de ? "Abbrechen" : "Cancel")
            hit("music.listRemove")
            hit("music.confirmEdit")
            sleep(2)
            snap("Removed")
            XCTAssertTrue(find("music.more.2").exists)
            XCTAssertFalse(find("music.more.3").exists)
            XCTAssertFalse(find(de ? "Nur verfügbare Titel werden angezeigt." : "Only the available songs are shown.").exists)
            app.navigationBars.buttons.firstMatch.tap()
            sleep(1)
            hit("An incomplete playlist")
            sleep(1)
            options(0)
            snap("Missing")
            XCTAssertTrue(find(de ? "Nur Lesen. Einige Titel fehlen." : "Read only. Some songs are missing.").exists)
            XCTAssertFalse(find("music.listRemove").exists)
            XCTAssertFalse(find("music.listDown").exists)
            hit("music.optionsDone")
            hit("music.play")
            hit("music.mini")
            XCTAssertTrue(find("music.queue").waitForExistence(timeout: 8))
            sleep(2)
            snap("Player")
            hit("music.options")
            XCTAssertTrue(find("music.star").waitForExistence(timeout: 8))
            snap("PlayerOptions")
            hit("music.optionsDone")
            XCTAssertTrue(find("music.queue").waitForExistence(timeout: 8))
            XCTAssertEqual(find("music.toggle").label, "Pause")
            hit("music.toggle")
        #endif
    }
}
#endif
