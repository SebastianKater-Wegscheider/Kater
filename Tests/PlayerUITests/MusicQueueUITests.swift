// SPDX-License-Identifier: MPL-2.0
#if os(iOS) && targetEnvironment(simulator)
import XCTest

/// Use a fresh phone and scripts/music_fixture.py --personal --port 18974 --duration 60.
final class MusicQueueUITests: XCTestCase {
    @MainActor func testEnglish() async throws { try await exercise(de: false) }
    @MainActor func testGerman() async throws { try await exercise(de: true) }

    @MainActor func testDownload() async throws { try await exercise(de: false, download: true) }
    @MainActor func testGermanDownload() async throws { try await exercise(de: true, download: true) }

    @MainActor private func exercise(de: Bool, download: Bool = false) async throws {
        let base = "http://127.0.0.1:18974"
        let check = try? await URLSession.shared.data(from: URL(string: base + "/fixture/personal")!)
        try XCTSkipUnless(check?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", de ? "(en)" : "(de)", "-language.interface", de ? "de" : "en"]
        continueAfterFailure = false
        app.launch()
        func find(_ name: String) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ OR label == %@", name, name)).firstMatch
        }
        func hit(_ name: String) {
            let item = find(name)
            XCTAssertTrue(item.waitForExistence(timeout: 10), name)
            item.tap()
        }
        try XCTSkipUnless(find("welcome.music").waitForExistence(timeout: 5), "Use a fresh simulator")
        hit("welcome.music")
        hit(de ? "Navidrome" : "DroppedNeedle")
        let mode = download ? "travel-" + UUID().uuidString.lowercased() : "full"
        for (name, value) in [("music.server", base + "/" + mode), ("music.username", "demo"), ("music.password", "demo")] {
            let field = find(name)
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.coordinate(withNormalizedOffset: .init(dx: 0.1, dy: 0.5)).tap()
            field.typeText(value)
            if name != "music.password" && app.keyboards.buttons["Return"].isHittable {
                app.keyboards.buttons["Return"].tap()
            }
        }
        hit("music.save")
        if find("Harbour Lights").waitForExistence(timeout: 5) { hit("Harbour Lights") }
        else { hit("Harbour Lights, Mara Vale") }
        if download {
            hit("music.download")
            hit(de ? "Abbrechen" : "Cancel")
            hit("music.download")
            hit("music.downloadConfirm")
            XCTAssertTrue(find("music.downloadStatus").wait(for: \.label, toEqual: de ? "Geladen" : "Downloaded", timeout: 15))
            app.terminate()
            let offline = try XCTUnwrap(URL(string: base + "/fixture/travel/" + mode + "/offline"))
            let (changed, _) = try await URLSession.shared.data(from: offline)
            XCTAssertEqual(changed, Data("fixture ready".utf8))
            app.launch()
            if !find("music.downloaded").waitForExistence(timeout: 3) { hit(de ? "Mediathek" : "Library") }
            hit("music.downloaded")
            hit("music.localPlay")
            XCTAssertTrue(find("music.toggle").wait(for: \.label, toEqual: "Pause", timeout: 10))
            XCTAssertEqual(find("music.mini").label, "Red Ferry")
            hit("music.mini")
            let slider = app.sliders.firstMatch
            XCTAssertTrue(slider.waitForExistence(timeout: 5))
            slider.adjust(toNormalizedSliderPosition: 0.60)
            XCTAssertGreaterThan(slider.normalizedSliderPosition, 0.4)
            hit("music.collapse")
            hit(de ? "Nächster Titel" : "Next Track")
            XCTAssertTrue(find("music.mini").wait(for: \.label, toEqual: "Soundings", timeout: 5))
            XCTAssertTrue(find("music.toggle").wait(for: \.label, toEqual: "Pause", timeout: 10))
            hit("music.toggle")
            hit("music.toggle")
            XCTAssertTrue(find("music.toggle").wait(for: \.label, toEqual: "Pause", timeout: 10))
            hit("music.removeDownload")
            hit(de ? "Abbrechen" : "Cancel")
            hit("music.removeDownload")
            hit("music.removeDownloadConfirm")
            XCTAssertTrue(find("music.mini").waitForNonExistence(timeout: 5))
            return
        }
        hit("music.play")
        XCTAssertTrue(find("music.toggle").wait(for: \.label, toEqual: "Pause", timeout: 10))
        XCTAssertEqual(find("music.mini").label, "Red Ferry")
        sleep(2)
        hit("music.toggle")
        hit("music.mini")
        hit("music.lyrics")
        hit(de ? "Abbrechen" : "Cancel")
        hit("music.lyrics")
        hit("music.lyricsConfirm")
        hit("music.lyric.1")
        hit("music.queue")
        hit(de ? "Fertig" : "Done")
        XCTAssertTrue(find("music.lyric.1").waitForExistence(timeout: 5))
        hit("music.lyricsClose")
        hit("music.queue")
        hit("music.upcoming.1")
        hit(de ? "Nach oben" : "Move Up")
        for _ in 0..<20 {
            if find("music.upcoming.0").value as? String == "Outer Bay" { break }
            try await Task.sleep(for: .milliseconds(150))
        }
        XCTAssertEqual(find("music.upcoming.0").value as? String, "Outer Bay")
        hit("music.clearUpcoming")
        hit(de ? "Abbrechen" : "Cancel")
        XCTAssertTrue(find("music.upcoming.1").exists)
        hit("music.clearUpcoming")
        hit("music.confirmClear")
        let empty = de ? "Keine weiteren Titel." : "No songs up next."
        XCTAssertTrue(find(empty).waitForExistence(timeout: 5))
        hit(de ? "Fertig" : "Done")
        hit("music.collapse")
        XCTAssertEqual(find("music.mini").label, "Red Ferry")
        app.terminate()
        app.launch()
        XCTAssertTrue(find("music.mini").waitForExistence(timeout: 10))
        XCTAssertEqual(find("music.mini").label, "Red Ferry")
        XCTAssertEqual(find("music.toggle").label, de ? "Abspielen" : "Play")
        hit("music.mini")
        hit("music.queue")
        XCTAssertTrue(find(empty).waitForExistence(timeout: 5))
    }
}
#endif
