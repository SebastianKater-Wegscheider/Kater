// SPDX-License-Identifier: MPL-2.0
#if targetEnvironment(simulator)
import XCTest

/// Use a fresh simulator and scripts/music_fixture.py --personal --port 18950.
/// Use port 18956 for artist tasks and port 18960 for playing a shared recording.
/// The simulator runs the production user flow. Only the server is a fixture.
final class PersonalCatalogueUITests: XCTestCase {
    @MainActor func testEnglish() async throws { try await exercise(de: false) }
    @MainActor func testGerman() async throws { try await exercise(de: true) }

    @MainActor func testArtistEnglish() async throws { try await exercise(de: false, artist: true) }
    @MainActor func testArtistGerman() async throws { try await exercise(de: true, artist: true) }

    private enum ListeningGoal {
        case now, requestAndPlay, stopWaiting

        var expectedActivity: String {
            switch self {
            case .now: "stream only"
            case .requestAndPlay: "one request and stream"
            case .stopWaiting: "one request only"
            }
        }
    }

    @MainActor func testAlbumPlayback() async throws { try await exercise(de: false, listen: .now, albumTap: true) }

    @MainActor func testAlbumUnavailable() async throws { try await exercise(de: true, albumTap: true) }

    @MainActor func testListenNow() async throws { try await exercise(de: false, listen: .now) }

    @MainActor func testRequestAndPlay() async throws { try await exercise(de: false, listen: .requestAndPlay) }

    #if os(iOS)
    @MainActor func testStopWaiting() async throws { try await exercise(de: true, listen: .stopWaiting) }
    @MainActor func testMissedAcknowledgement() async throws { try await exercise(de: false, interrupted: true) }
    @MainActor func testSameSongOnBothLibraries() async throws { try await exercise(de: false, paired: true, copies: true) }
    @MainActor func testPairedLibrary() async throws { try await exercise(de: false, paired: true) }
    #endif

    @MainActor private func exercise(de: Bool, paired: Bool = false, interrupted: Bool = false,
                                     artist: Bool = false, copies: Bool = false, listen: ListeningGoal? = nil,
                                     albumTap: Bool = false) async throws {
        let base = artist ? "http://127.0.0.1:18956" : copies ? "http://127.0.0.1:18960" : "http://127.0.0.1:18950"
        let check = try? await URLSession.shared.data(from: URL(string: base + "/fixture/personal")!)
        try XCTSkipUnless(check?.0 == Data("Kater fictional service".utf8), "Requires the local music fixture")
        let prefix = artist ? "/artist/s" : interrupted ? "/lost/s" : copies ? "/full/s" : "/s"
        let path = (listen == .now ? "/instant/s" : prefix) + String(Int.random(in: 10000...99999))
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
        var selectedAt = 0.0
        func hit(_ name: String) {
            let item = find(name)
            if !item.waitForExistence(timeout: 8) { snap("Failed"); XCTFail("Missing " + name); return }
            #if os(tvOS)
                sleep(1)
                let cell = app.cells.containing(NSPredicate(format: "identifier == %@ OR label == %@", name, name)).firstMatch
                func focused() -> Bool { item.hasFocus || (cell.exists && cell.hasFocus) }
                for _ in 0..<12 {
                    if focused() { break }
                    if name == "catalogue.artist", app.buttons.matching(identifier: name).element(boundBy: 1).hasFocus {
                        XCUIRemote.shared.press(.left)
                    } else if name == "catalogue.search" {
                        XCUIRemote.shared.press(.right)
                    } else if name == "catalogue.request" && (artist || find("catalogue.refresh").hasFocus) {
                        XCUIRemote.shared.press(.up)
                    } else if name == "catalogue.query" && find("catalogue.activity").hasFocus {
                        XCUIRemote.shared.press(.up)
                    } else { XCUIRemote.shared.press(.down) }
                }
                if !focused() { snap("Failed"); XCTFail("Focus " + name); return }
                selectedAt = ProcessInfo.processInfo.systemUptime
                XCUIRemote.shared.press(.select)
            #else
                // A partially visible control can still report hittable under
                // the floating tab bar. Bring its centre clear of that bar.
                if artist, name.hasPrefix("catalogue."),
                   item.frame.midY > app.frame.maxY - 96, item.frame.minY < app.frame.maxY {
                    app.swipeUp()
                }
                selectedAt = ProcessInfo.processInfo.systemUptime
                item.tap()
            #endif
        }
        #if os(iOS)
            let phone = UIDevice.current.userInterfaceIdiom == .phone
            func discover() {
                if phone {
                    hit(de ? "Suche" : "Search")
                    for name in ["Continue", "Fortfahren"] where app.buttons[name].firstMatch.exists {
                        app.buttons[name].firstMatch.tap()
                    }
                } else {
                    hit(de ? "Entdecken" : "Discover")
                }
            }
        #else
            let phone = false
        #endif
        func search(_ term: String) {
            #if os(iOS)
                if phone {
                    let field = app.searchFields.firstMatch
                    field.tap()
                    field.typeText(term + "\n")
                    return
                }
            #endif
            hit("catalogue.query")
            let field = find("catalogue.query")
            field.typeText(term)
            #if os(tvOS)
                XCUIRemote.shared.press(.menu)
            #else
                if artist && de {
                    field.typeText("\n")
                    return
                }
            #endif
            hit("catalogue.search")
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
            hit("DroppedNeedle")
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
                    if phone, app.keyboards.buttons["Return"].isHittable {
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
            XCTAssertTrue(find("music.server").waitForNonExistence(timeout: 8))
        }
        sleep(3)
        snap("Library")
        #if os(tvOS)
            if !find("catalogue.explore").exists {
                XCUIRemote.shared.press(.menu)
                sleep(1)
                snap("Sidebar")
                XCUIRemote.shared.press(.down)
                sleep(1)
                snap("Selected")
                XCUIRemote.shared.press(.select)
                sleep(1)
            }
        #else
            if !paired, !phone || !interrupted { discover() }
        #endif
        snap("Discover")
        #if os(iOS)
            if paired {
                hit("browse.sources")
                let disclosure = app.collectionViews.buttons["Sources"].firstMatch
                if disclosure.waitForExistence(timeout: 3) {
                    disclosure.tap()
                } else {
                    app.cells.containing(.staticText, identifier: "Sources").firstMatch.tap()
                }
                hit("music.add.navidrome")
                let option = app.switches["Use a player API key"].firstMatch
                XCTAssertTrue(option.waitForExistence(timeout: 5))
                option.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
                XCTAssertFalse(find("music.username").waitForExistence(timeout: 1))
                for (fieldName, value) in [("music.server", base + (copies ? "" : "/empty") + path), ("music.password", "demo")] {
                    let field = find(fieldName)
                    field.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
                    sleep(1)
                    field.typeText(value)
                    if fieldName == "music.server", app.keyboards.buttons["Return"].isHittable {
                        app.keyboards.buttons["Return"].tap()
                        sleep(1)
                    }
                }
                hit("music.save")
                sleep(3)
                snap("Preferred")
                discover()
                if copies {
                    search("Clear Sky")
                    XCTAssertTrue(find("music.more.0").waitForExistence(timeout: 9))
                    XCTAssertFalse(find("music.more.1").exists)
                    snap("Both")
                    hit("music.more.0")
                    sleep(1)
                    snap("More")
                    XCTAssertTrue(find("Navidrome").exists)
                    hit("DroppedNeedle")
                    sleep(1)
                    snap("Switched")
                    XCTAssertTrue(find("Elin West · DroppedNeedle").exists)
                    XCTAssertFalse(find("music.mini").exists)
                    hit("Clear Sky")
                    XCTAssertTrue(find("music.mini").waitForExistence(timeout: 8))
                    sleep(2)
                    snap("Playing")
                    let report = try await URLSession.shared.data(from: URL(string: base + "/fixture/observed" + path)!)
                    XCTAssertEqual(report.0, Data("selected copy only".utf8))
                    return
                }
            }
        #endif
        if phone && interrupted {
            hit("catalogue.explore")
            #if os(iOS)
                for name in ["Continue", "Fortfahren"] where app.buttons[name].firstMatch.exists {
                    app.buttons[name].firstMatch.tap()
                }
            #endif
        } else {
            hit(phone ? (de ? "Katalog" : "Catalogue") : "catalogue.explore")
        }
        if paired {
            XCTAssertTrue(find("Choose a DroppedNeedle catalogue").waitForExistence(timeout: 5))
            snap("Pair")
            hit("DroppedNeedle")
        }
        sleep(1)
        snap("Consent")
        hit("catalogue.connect")
        XCTAssertTrue(find("catalogue.code").waitForExistence(timeout: 5))
        XCTAssertEqual(find("catalogue.code").label, "KTR-6Z8")
        snap("Approval")
        XCTAssertTrue(find(phone ? "catalogue.activity" : "catalogue.query").waitForExistence(timeout: 15))
        sleep(1)
        snap("Catalogue")
        if interrupted {
            search("No such recording")
            XCTAssertTrue(find("No results").waitForExistence(timeout: 8))
            snap("Empty")
            #if os(iOS)
                if phone { app.searchFields.firstMatch.buttons.firstMatch.tap() }
                else { hit("Clear Search") }
            #endif
        }
        if albumTap {
            search("Night Windows")
            hit("catalogue.tile")
            XCTAssertTrue(find("catalogue.albumSong").waitForExistence(timeout: 8))
            snap("AlbumBefore")
            #if os(tvOS)
                hit("catalogue.albumSong")
                let title = "Clear Sky"
            #else
                let song = app.buttons.matching(identifier: "catalogue.albumSong").element(boundBy: 1)
                if song.frame.midY > app.frame.maxY - 96 { app.swipeUp() }
                song.tap()
                let title = "The Last Train"
            #endif
            let mini = find("music.mini")
            if listen == .now {
                XCTAssertTrue(mini.waitForExistence(timeout: 12))
                XCTAssertEqual(mini.label, title)
                XCTAssertTrue(find("music.toggle").wait(for: \.label, toEqual: "Pause", timeout: 10))
                XCTAssertTrue(find("catalogue.albumSong").exists)
                snap("AlbumPlaying")
            } else {
                XCTAssertTrue(find("catalogue.retryPlay").waitForExistence(timeout: 12))
                XCTAssertTrue(find("catalogue.rowRequest").waitForExistence(timeout: 8))
                XCTAssertTrue(find("catalogue.albumSong").exists)
                XCTAssertFalse(mini.exists)
                snap("AlbumUnavailable")
                hit("catalogue.rowRequest")
                XCTAssertTrue(find("catalogue.cancel").waitForExistence(timeout: 6))
                XCTAssertTrue(app.debugDescription.contains(title))
                snap("RowConfirm")
                hit("catalogue.cancel")
                XCTAssertTrue(find("catalogue.albumSong").waitForExistence(timeout: 6))
            }
            let report = try await URLSession.shared.data(from: URL(string: base + "/fixture/observed" + path)!)
            XCTAssertEqual(String(decoding: report.0, as: UTF8.self), listen == .now ? "stream only" : "no write or stream")
            #if os(tvOS)
                XCUIRemote.shared.press(.menu)
            #else
                app.navigationBars.buttons.firstMatch.tap()
            #endif
            XCTAssertTrue(find("catalogue.tile").waitForExistence(timeout: 7))
            XCTAssertEqual(mini.exists, listen == .now)
            return
        }
        search(artist ? "Harbour Lights" : "Red Ferry")
        if artist {
            let band = find("catalogue.artist")
            XCTAssertTrue(band.waitForExistence(timeout: 8))
            sleep(1)
            snap("Results")
            #if os(iOS)
                XCTAssertTrue(band.label.contains("Canadian rock band") || find("Canadian rock band").exists)
                XCTAssertLessThan(band.frame.minY, find("catalogue.result").frame.minY)
                let second = app.buttons.matching(identifier: "catalogue.artist").element(boundBy: 1)
                XCTAssertTrue(second.exists)
                second.tap()
                XCTAssertTrue(find("catalogue.tile").waitForExistence(timeout: 7))
                XCTAssertTrue(app.debugDescription.contains("遠い波"))
                XCTAssertFalse(app.debugDescription.contains("Night Windows"))
                snap("Other")
                app.navigationBars.buttons.firstMatch.tap()
            #endif
            #if os(tvOS)
                XCUIRemote.shared.press(.down)
                sleep(1)
                let artists = app.buttons.matching(identifier: "catalogue.artist")
                if artists.element(boundBy: 1).hasFocus { XCUIRemote.shared.press(.left) }
                XCTAssertTrue(band.hasFocus)
                XCUIRemote.shared.press(.right)
                XCTAssertTrue(artists.element(boundBy: 1).hasFocus)
                XCUIRemote.shared.press(.left)
                XCTAssertTrue(band.hasFocus)
                snap("FocusedArtist")
            #endif
            hit("catalogue.artist")
            XCTAssertTrue(find("catalogue.tile").waitForExistence(timeout: 7))
            // The release endpoint lists In Oslo first. Only the selected band's chart
            // puts Night Windows (the record with Clear Sky) at the front.
            XCTAssertTrue(find("catalogue.tile").label.contains("Night Windows"))
            XCTAssertTrue(app.debugDescription.contains("Saltwater"))
            sleep(1)
            snap("Releases")
            hit("catalogue.tile")
            XCTAssertTrue(find("catalogue.albumSong").waitForExistence(timeout: 7))
            XCTAssertTrue(app.debugDescription.contains("Clear Sky"))
            XCTAssertTrue(find("catalogue.request").waitForExistence(timeout: 7))
            snap("Record")
            #if os(iOS)
                hit("catalogue.albumSong")
                XCTAssertTrue(find("catalogue.rowRequest").waitForExistence(timeout: 8))
                XCTAssertTrue(find("catalogue.albumSong").exists)
                snap("Song")
            #endif
            hit("catalogue.request")
            sleep(1)
            snap("Confirm")
            hit("catalogue.cancel")
            hit("catalogue.request")
            hit("catalogue.send")
            XCTAssertTrue(find("catalogue.status").waitForExistence(timeout: 8))
            let report = try await URLSession.shared.data(from: URL(string: base + "/fixture/observed" + path)!)
            XCTAssertEqual(String(decoding: report.0, as: UTF8.self), "one album by the selected band")
            snap("Sent")
            #if os(tvOS)
                XCUIRemote.shared.press(.menu)
                XCTAssertTrue(find("catalogue.tile").waitForExistence(timeout: 7))
                XCUIRemote.shared.press(.menu)
                XCTAssertTrue(find("catalogue.artist").waitForExistence(timeout: 7))
                snap("Back")
            #endif
            #if os(iOS)
                app.navigationBars.buttons.firstMatch.tap()
                app.navigationBars.buttons.firstMatch.tap()
                XCTAssertTrue(find("catalogue.artist").waitForExistence(timeout: 7))
                XCTAssertEqual((phone ? app.searchFields.firstMatch : find("catalogue.query")).value as? String, "Harbour Lights")
                hit("catalogue.moreSongs")
                XCTAssertFalse(find("catalogue.moreSongs").exists)
                snap("Expanded")
            #endif
            return
        }
        sleep(1)
        snap("Results")
        hit("catalogue.result")
        if let listen {
            let mini = find("music.mini")
            let waiting = find("catalogue.stopWaiting")
            if listen != .now {
                XCTAssertTrue(find("catalogue.request").waitForExistence(timeout: 10))
                XCTAssertFalse(mini.exists)
                snap("Unavailable")
                hit("catalogue.request")
                XCTAssertTrue(find("catalogue.requestPlay").waitForExistence(timeout: 8))
                XCTAssertTrue(find("catalogue.send").exists)
                snap("ConfirmPlay")
                hit("catalogue.requestPlay")
                XCTAssertTrue(waiting.waitForExistence(timeout: 8))
                snap("Waiting")
            }
            if listen == .stopWaiting {
                hit("catalogue.stopWaiting")
                XCTAssertTrue(waiting.waitForNonExistence(timeout: 5))
                XCTAssertFalse(mini.exists)
                snap("Stopped")
                // Observe the delayed index too. A late match must leave playback idle.
                XCTAssertTrue(find("catalogue.play").waitForExistence(timeout: 35))
                XCTAssertFalse(mini.exists)
                snap("ReadyAfterStop")
            } else {
                XCTAssertTrue(mini.waitForExistence(timeout: listen == .now ? 12 : 35))
                let visible = ProcessInfo.processInfo.systemUptime - selectedAt
                XCTAssertEqual(mini.label, "Red Ferry")
                XCTAssertTrue(find("music.toggle").wait(for: \.label, toEqual: "Pause", timeout: 10))
                // UI upper bound including event delivery and accessibility polling.
                let elapsed = ProcessInfo.processInfo.systemUptime - selectedAt
                print("Catalogue selection to mini player and Pause control (seconds)", visible, elapsed)
                XCTAssertFalse(waiting.exists)
                snap("Playing")
                #if os(iOS)
                    if listen == .now {
                        hit("music.mini")
                        XCTAssertTrue(find("music.queue").waitForExistence(timeout: 8))
                        snap("Player")
                        hit("music.collapse")
                        XCTAssertTrue(find("catalogue.play").waitForExistence(timeout: 8))
                        XCTAssertEqual(mini.label, "Red Ferry")
                        snap("Back")
                    }
                #elseif os(tvOS)
                    XCUIRemote.shared.press(.menu)
                    let result = find("catalogue.result")
                    XCTAssertTrue(result.waitForExistence(timeout: 8))
                    XCTAssertEqual(mini.label, "Red Ferry")
                    let cell = app.cells.containing(NSPredicate(format: "identifier == %@", "catalogue.result")).firstMatch
                    XCTAssertTrue(result.hasFocus || (cell.exists && cell.hasFocus))
                    snap("ReturnFocus")
                #endif
            }
            let report = try await URLSession.shared.data(from: URL(string: base + "/fixture/observed" + path)!)
            XCTAssertEqual((report.1 as? HTTPURLResponse)?.statusCode, 200)
            XCTAssertEqual(String(decoding: report.0, as: UTF8.self), listen.expectedActivity)
            return
        }
        sleep(1)
        snap("Detail")
        #if os(iOS)
            if interrupted {
                app.navigationBars.buttons.firstMatch.tap()
                XCTAssertTrue(find("catalogue.result").waitForExistence(timeout: 8))
                XCTAssertEqual((phone ? app.searchFields.firstMatch : find("catalogue.query")).value as? String, "Red Ferry")
                hit("catalogue.result")
            }
        #endif
        hit("catalogue.request")
        sleep(1)
        snap("Confirm")
        hit("catalogue.cancel")
        sleep(1)
        hit("catalogue.request")
        hit("catalogue.send")
        sleep(1)
        snap("Sent")
        XCTAssertTrue(find("catalogue.status").waitForExistence(timeout: 5))
        XCTAssertTrue(find("catalogue.play").waitForExistence(timeout: 28))
        snap("Ready")
        if paired {
            XCTAssertTrue(find("DroppedNeedle").exists)
            XCTAssertFalse(find("Navidrome").exists)
            XCTAssertEqual(app.buttons.matching(identifier: "catalogue.play").count, 1)
        }
        hit("catalogue.play")
        XCTAssertTrue(find("music.mini").waitForExistence(timeout: 8))
        let toggle = find("music.toggle")
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 10))
        sleep(3)
        snap("Playing")
        #if os(iOS)
            hit("music.mini")
            sleep(2)
            snap("Player")
            XCTAssertTrue(find("music.queue").waitForExistence(timeout: 8))
            if paired {
                let report = try await URLSession.shared.data(from: URL(string: base + "/fixture/observed" + path)!)
                XCTAssertEqual(String(decoding: report.0, as: UTF8.self), "one recording, DroppedNeedle only")
                return
            }
            app.terminate()
            app.launch()
            sleep(3)
            discover()
            hit(phone ? (de ? "Katalog" : "Catalogue") : "catalogue.explore")
            XCTAssertTrue(find(phone ? "catalogue.activity" : "catalogue.query").waitForExistence(timeout: 12))
            XCTAssertFalse(find("catalogue.connect").exists)
            hit("catalogue.activity")
            XCTAssertTrue(find("catalogue.result").waitForExistence(timeout: 6))
            snap("Restored")
            hit("catalogue.result")
            XCTAssertTrue(find("catalogue.play").waitForExistence(timeout: 8))
            if interrupted {
                XCTAssertFalse(find("catalogue.request").exists)
                let report = try await URLSession.shared.data(from: URL(string: base + "/fixture/observed" + path)!)
                XCTAssertEqual(String(decoding: report.0, as: UTF8.self), "one write after disconnect")
                return
            }
            app.navigationBars.buttons.firstMatch.tap()
            app.navigationBars.buttons.firstMatch.tap()
            hit("catalogue.tile")
            hit("catalogue.request")
            sleep(1)
            snap("AlbumConfirm")
            hit("catalogue.send")
            XCTAssertTrue(find("catalogue.album").waitForExistence(timeout: 28))
            hit("catalogue.album")
            XCTAssertTrue(find("music.play").waitForExistence(timeout: 8))
            snap("Album")
        #endif
    }
}
#endif
