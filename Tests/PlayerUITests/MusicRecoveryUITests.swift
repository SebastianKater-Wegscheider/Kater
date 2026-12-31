// SPDX-License-Identifier: MPL-2.0
#if targetEnvironment(simulator)
import XCTest

/// Use a fresh simulator and scripts/music_fixture.py --personal --port 18954.
/// The simulator runs the production user flow. Only the server is a fixture.
final class MusicRecoveryUITests: XCTestCase {
    @MainActor func testEnglish() async throws { try await exercise(de: false) }
    @MainActor func testGerman() async throws { try await exercise(de: true) }

    @MainActor func testDevicePasswordDuringQueue() async throws { try await exercise(de: false, queue: true) }
    #if os(iOS)
    @MainActor func testNamedLoginDuringQueue() async throws { try await exercise(de: true, queue: true) }
    @MainActor func testRotateKey() async throws { try await exercise(de: true, key: true) }
    #endif

    @MainActor private func exercise(de: Bool, key: Bool = false, queue: Bool = false) async throws {
        let base = "http://127.0.0.1:18954"
        let check = try? await URLSession.shared.data(from: URL(string: base + "/fixture/personal")!)
        try XCTSkipUnless(check?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        let path = (queue ? "/rotatequeue" : "/rotate") + String(Int.random(in: 10000...99999)) + "/proxy/music"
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
                    if name == "Harbour Lights" && app.buttons["Harbour Lights, Mara Vale"].firstMatch.exists {
                        return app.buttons["Harbour Lights, Mara Vale"].firstMatch.hasFocus
                    }
                    return false
                }
                for _ in 0..<12 {
                    if focused() { break }
                    if name == "music.renew" && queue {
                        XCUIRemote.shared.press(.up)
                    } else if name == "Next Track" && (find("music.mini").hasFocus || find("music.toggle").hasFocus) {
                        XCUIRemote.shared.press(.right)
                    } else if name == "music.mini" && (find("Next Track").hasFocus || find("music.toggle").hasFocus) {
                        XCUIRemote.shared.press(.left)
                    } else if name == "music.renewSecret" && find("music.renewSubmit").hasFocus {
                        XCUIRemote.shared.press(.up)
                    } else { XCUIRemote.shared.press(.down) }
                }
                if !focused() { snap("Failed"); XCTFail("Focus " + name); return }
                XCUIRemote.shared.press(.select)
            #else
                if queue, name == "music.toggle", !item.isHittable {
                    let controls = app.buttons.matching(identifier: name).allElementsBoundByIndex
                    guard let visible = controls.last(where: { $0.isHittable }) else {
                        snap("Failed")
                        XCTFail("Missing visible play control")
                        return
                    }
                    visible.tap()
                } else {
                    item.tap()
                }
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
            #if os(iOS)
            if key {
                let toggle = find("music.useKey")
                toggle.coordinate(withNormalizedOffset: .init(dx: 0.94, dy: 0.5)).tap()
                XCTAssertTrue(find("music.username").waitForNonExistence(timeout: 5))
            }
            #endif
            for (name, value) in [("music.server",base + path),("music.username","demo"),("music.password","demo")] {
                if key && name == "music.username" { continue }
                #if os(iOS)
                    let field = find(name)
                    if app.frame.width >= 600 { field.tap() }
                    else { field.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap() }
                    sleep(1)
                    if name == "music.username" { snap("Entered") }
                    field.typeText(app.frame.width >= 600 ? value + "\n" : value)
                    if name != "music.password" && app.frame.width < 600 && app.keyboards.buttons["Return"].isHittable {
                        app.keyboards.buttons["Return"].tap()
                        sleep(1)
                    }
                #else
                    hit(name)
                    find(name).typeText(value)
                #endif
                #if os(tvOS)
                    if name == "music.server" {
                        // Wait for the keyboard to finish committing the proxy path.
                        for _ in 0..<20 {
                            if find(name).value as? String == value { break }
                            try await Task.sleep(for: .milliseconds(150))
                        }
                        XCTAssertEqual(find(name).value as? String, value)
                    }
                    XCUIRemote.shared.press(.menu)
                #endif
            }
            hit("music.save")
            XCTAssertTrue(find("music.server").waitForNonExistence(timeout: 8))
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
        if queue {
            hit("music.play")
            XCTAssertTrue(find("music.toggle").wait(for: \.label, toEqual: "Pause", timeout: 10))
            XCTAssertEqual(find("music.mini").label, "Red Ferry")
            hit(de ? "Nächster Titel" : "Next Track")
            XCTAssertTrue(find("music.mini").wait(for: \.label, toEqual: "Soundings", timeout: 8))
            hit("music.mini")
            XCTAssertTrue(find("music.queue").waitForExistence(timeout: 8))
            XCTAssertTrue(find("music.renew").waitForExistence(timeout: 8))
        }
        sleep(2)
        snap("Expired")
        XCTAssertTrue(find("music.renew").exists)
        #if os(iOS)
        if queue {
            XCTAssertTrue(find("music.renew").isHittable)
            XCTAssertEqual(find("music.renew").label, de ? "Erneut anmelden" : "Sign In Again")
            continueAfterFailure = true
            try app.performAccessibilityAudit(for: [.contrast, .textClipped, .sufficientElementDescription, .trait])
            continueAfterFailure = false
        }
        #endif
        hit("music.renew")
        sleep(1)
        snap("Renew")
        XCTAssertFalse(find("music.server").exists)
        XCTAssertFalse(find("music.username").exists)
        #if os(tvOS)
            XCUIRemote.shared.press(.menu)
        #else
            hit("music.renewCancel")
        #endif
        XCTAssertTrue(find("music.renew").waitForExistence(timeout: 7))
        hit("music.renew")
        func fill(_ value: String) {
            hit("music.renewSecret")
            sleep(1)
            find("music.renewSecret").typeText(value)
            #if os(tvOS)
                XCUIRemote.shared.press(.menu)
            #endif
            hit("music.renewSubmit")
            if key {
                XCTAssertTrue(find("music.replaceKey").waitForExistence(timeout: 7))
                if value == "wrong" {
                    snap("KeyDecision")
                    hit("Abbrechen")
                    XCTAssertTrue(find("music.renewSubmit").exists)
                    hit("music.renewSubmit")
                }
                hit("music.replaceKey")
            }
        }
        fill("wrong")
        XCTAssertTrue(find("music.renewFailure").waitForExistence(timeout: 8))
        snap("Rejected")
        fill("again")
        if queue {
            XCTAssertTrue(find("music.renew").waitForNonExistence(timeout: 9))
            XCTAssertTrue(find("music.toggle").wait(for: \.label, toEqual: de ? "Abspielen" : "Play", timeout: 8))
            XCTAssertTrue(find("Soundings").exists)
            snap("Paused")
            #if os(tvOS)
                XCUIRemote.shared.press(.playPause)
            #else
                hit("music.toggle")
            #endif
            XCTAssertTrue(find("music.toggle").wait(for: \.label, toEqual: "Pause", timeout: 9))
            sleep(3)
            XCTAssertTrue(find("Soundings").exists)
            XCTAssertFalse(find("music.renew").exists)
            snap("Resumed")
            #if os(tvOS)
                XCUIRemote.shared.press(.playPause)
                XCUIRemote.shared.press(.menu)
            #else
                hit("music.toggle")
                hit("music.collapse")
            #endif
            XCTAssertEqual(find("music.mini").label, "Soundings")
            app.terminate()
            app.launch()
            XCTAssertTrue(find("music.mini").waitForExistence(timeout: 10))
            XCTAssertEqual(find("music.mini").label, "Soundings")
            XCTAssertEqual(find("music.toggle").label, de ? "Abspielen" : "Play")
            #if os(iOS)
                hit(de ? "Nächster Titel" : "Next Track")
                XCTAssertTrue(find("music.mini").wait(for: \.label, toEqual: "Outer Bay", timeout: 9))
                XCTAssertTrue(find("music.toggle").wait(for: \.label, toEqual: "Pause", timeout: 9))
                hit("music.toggle")
            #endif
            snap("Relaunch")
            return
        }
        if key {
            XCTAssertTrue(find("music.renewSubmit").waitForNonExistence(timeout: 9))
            XCTAssertTrue(find("Harbour Lights").waitForExistence(timeout: 8))
            XCTAssertFalse(find("music.play").exists)
            hit("Harbour Lights")
        }
        XCTAssertTrue(find("music.play").waitForExistence(timeout: 9))
        sleep(1)
        snap("Returned")
        XCTAssertTrue(find("Harbour Lights").exists)
        XCTAssertFalse(find("music.renew").exists)
        XCTAssertFalse(find("music.mini").exists)
        app.terminate()
        app.launch()
        XCTAssertTrue(find("Harbour Lights").waitForExistence(timeout: 10) ||
                      app.buttons["Harbour Lights, Mara Vale"].exists)
        XCTAssertFalse(find("music.renew").exists)
        snap("Relaunch")
    }
}
#endif
