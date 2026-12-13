import XCTest

/// Run only on a disposable simulator with the development loopback servers.
@MainActor
final class PlayerUITests: XCTestCase {
    private func launch(fixtures: Bool = true) throws -> XCUIApplication {
        #if !targetEnvironment(simulator)
            throw XCTSkip("These checks require the Mac loopback test servers in Simulator.")
        #else
            continueAfterFailure = false
            let app = XCUIApplication()
            if fixtures { app.launchArguments = ["--local-fixtures", "--muted"] }
            app.launch()
            return app
        #endif
    }

    private func record(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    #if os(iOS)
        func testAccessibleBrowsing() throws {
            let app = try launch()
            let play = app.buttons["featured.play"].firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 45))
            func audit() throws {
                // XCTest samples pixels behind floating system bars. Audit those
                // labels a second time after scrolling them into the readable area.
                let nav = app.navigationBars.firstMatch
                let tabs = app.tabBars.firstMatch
                let top = nav.exists ? nav.frame.maxY : app.frame.minY
                let bottom = tabs.exists && tabs.frame.midY > app.frame.midY ? tabs.frame.minY : app.frame.maxY
                var above: [XCUIElement] = []
                var below: [XCUIElement] = []
                func auditContrast(collect: Bool) throws {
                    try app.performAccessibilityAudit(for: .contrast) { issue in
                        guard issue.auditType == .contrast, let element = issue.element,
                            element.elementType == .staticText
                        else { return false }
                        let bounds = element.frame
                        if bounds.maxY > bottom {
                            if collect { below.append(element) }
                        } else if bounds.minY < top {
                            if collect { above.append(element) }
                        } else {
                            return false
                        }
                        return true
                    }
                }
                func scroll(_ fraction: CGFloat) {
                    // A drag starting on the guide's segmented control can change
                    // the filter instead of revealing the programme below it.
                    let margin = 1 - 12 / app.frame.width
                    let from = app.coordinate(withNormalizedOffset: CGVector(dx: margin, dy: 0.5 + fraction / 2))
                    let to = app.coordinate(withNormalizedOffset: CGVector(dx: margin, dy: 0.5 - fraction / 2))
                    from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
                }
                try auditContrast(collect: true)
                for (items, distance) in [(above, -0.36), (below, 0.36)] where !items.isEmpty {
                    scroll(distance)
                    for item in items {
                        XCTAssertTrue(item.exists)
                        XCTAssertGreaterThanOrEqual(item.frame.minY, top)
                        XCTAssertLessThanOrEqual(item.frame.maxY, bottom)
                    }
                    record("Contrast recheck")
                    try auditContrast(collect: false)
                    scroll(-distance)
                }
                try app.performAccessibilityAudit(
                    for: [.textClipped, .hitRegion, .sufficientElementDescription, .trait])
            }
            continueAfterFailure = true
            record("Home accessibility")
            XCTAssertTrue(play.isHittable)
            XCTAssertFalse((play.value as? String ?? "").isEmpty)
            try audit()
            app.buttons["Library"].firstMatch.tap()
            record("Library accessibility")
            try audit()
            app.buttons["Live TV"].firstMatch.tap()
            record("Guide accessibility")
            try audit()
            let star = app.buttons["Add to favourites, Field One"].firstMatch
            XCTAssertTrue(star.waitForExistence(timeout: 8))
            star.tap()
            XCTAssertTrue(app.buttons["Remove from favourites, Field One"].waitForExistence(timeout: 8))
            record("Channel accessibility")
            try audit()
            app.buttons["Search"].firstMatch.tap()
            let search = app.searchFields.firstMatch
            guard search.waitForExistence(timeout: 10) else {
                record("Missing search field")
                XCTFail("Search needs a visible field on the first tap.")
                return
            }
            search.tap()
            search.typeText("alpine\n")
            XCTAssertTrue(app.buttons["channel.Alpine"].waitForExistence(timeout: 8))
            record("Search accessibility")
            let film = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Alpine Light")).firstMatch
            for _ in 0..<5 where !film.isHittable { app.swipeUp() }
            XCTAssertTrue(film.waitForExistence(timeout: 8))
            XCTAssertTrue(film.isHittable)
            record("Film search result")
        }
    #endif

    func testWelcome() throws {
        let app = try launch(fixtures: false)
        XCTAssertTrue(app.staticTexts["What do you want to watch?"].waitForExistence(timeout: 12))
        record("First launch")
        #if os(iOS)
            let playlist = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "M3U playlist")).firstMatch
            XCTAssertTrue(playlist.waitForExistence(timeout: 5))
            playlist.tap()
            let field = app.secureTextFields["Playlist URL"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            let remember = app.switches["Remember on this device"].firstMatch
            if (remember.value as? String) == "1" {
                remember.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            }
            XCTAssertEqual(remember.value as? String, "0")
            field.tap()
            field.typeText("http://127.0.0.1:18791/channels.m3u")
            let connect = app.buttons["Connect"].firstMatch
            for _ in 0..<4 where !connect.isHittable {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.41))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.18))
                from.press(forDuration: 0.08, thenDragTo: to)
            }
            XCTAssertTrue(connect.waitForExistence(timeout: 6))
            connect.tap()
            XCTAssertTrue(app.buttons["channel.Field One"].waitForExistence(timeout: 12))
            XCTAssertTrue(field.waitForNonExistence(timeout: 8))
            record("Playlist alone")
        #endif
    }

    /// The origin playback check leaves S1 E1 paused near 18:42 with English captions.
    func testEpisode() async throws {
        let app = try launch()
        let resume = app.buttons["featured.play"].firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 20))
        XCTAssertTrue(resume.label.contains("Resume"), "The generated episode needs a resume point.")
        record("Continue watching")
        #if os(iOS)
            resume.tap()
            let tracks = app.buttons["playback.tracks"]
            XCTAssertTrue(tracks.waitForExistence(timeout: 60))
            tracks.tap()
            let subtitles = app.buttons["subtitle.3"]
            XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 8))
            for _ in 0..<5 where !subtitles.isHittable { app.swipeUp() }
            XCTAssertTrue(subtitles.waitForExistence(timeout: 6))
            record("Audio and subtitles")
            subtitles.tap()
            XCTAssertTrue(app.staticTexts["Back at the lake"].waitForExistence(timeout: 20))
            record("Episode with captions")
            app.buttons["playback.close"].tap()
        #elseif os(tvOS)
            let remote = XCUIRemote.shared
            if !resume.hasFocus { remote.press(.down) }
            XCTAssertTrue(resume.hasFocus)
            record("Focused resume")
            remote.press(.select)
            XCTAssertTrue(app.buttons["playback.tracks"].waitForExistence(timeout: 60))
            let caption = app.staticTexts["Back at the lake"]
            XCTAssertTrue(caption.waitForExistence(timeout: 12))
            let raised = caption.frame.midY
            record("Episode on TV")
            XCTAssertTrue(app.buttons["playback.tracks"].waitForNonExistence(timeout: 8))
            XCTAssertTrue(caption.exists)
            record("System timeline")
            for _ in 0..<24 {
                if caption.frame.midY > raised + 100 { break }
                try await Task.sleep(for: .milliseconds(250))
            }
            XCTAssertGreaterThan(caption.frame.midY, raised + 100)
            record("TV captions without controls")
            remote.press(.menu)
        #endif
        XCTAssertTrue(resume.waitForExistence(timeout: 6))
    }

    func testLiveTV() async throws {
        let app = try launch()
        let field = app.buttons["channel.Field One"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        record("Home")
        #if os(iOS)
            let tab = app.buttons["Live TV"].firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 5))
            tab.tap()
            let favourite = app.buttons["Add to favourites, Field One"].firstMatch
            XCTAssertTrue(favourite.waitForExistence(timeout: 5))
            favourite.tap()
            XCTAssertTrue(app.buttons["Remove from favourites, Field One"].waitForExistence(timeout: 5))
            record("Guide")
            field.tap()
            let close = app.buttons["playback.close"]
            XCTAssertTrue(close.waitForExistence(timeout: 35))
            record("Playing live")
            app.buttons["Next channel"].tap()
            XCTAssertTrue(app.staticTexts["Alpine"].waitForExistence(timeout: 12))
            XCTAssertTrue(close.waitForExistence(timeout: 35))
            record("Second live channel")
            close.tap()
            XCTAssertTrue(app.buttons["channel.Alpine"].waitForExistence(timeout: 6))
            record("Return to guide")
            if UIDevice.current.userInterfaceIdiom == .pad {
                let window = app.windows.firstMatch
                let original = window.frame.width
                defer { XCUIDevice.shared.orientation = .portrait }
                XCUIDevice.shared.orientation = .landscapeLeft
                for _ in 0..<40 {
                    if window.frame.width > original + 100 { break }
                    try await Task.sleep(for: .milliseconds(250))
                }
                XCTAssertGreaterThan(window.frame.width, original + 100)
                XCTAssertTrue(field.waitForExistence(timeout: 10))
                record("Wide guide")
                field.tap()
                XCTAssertTrue(close.waitForExistence(timeout: 35))
                record("Wide playback")
                close.tap()
                XCTAssertTrue(field.waitForExistence(timeout: 6))
            }
        #elseif os(tvOS)
            let remote = XCUIRemote.shared
            for _ in 0..<4 where !field.hasFocus { remote.press(.down) }
            XCTAssertTrue(field.hasFocus)
            record("Focus on channel")
            remote.press(.select)
            XCTAssertTrue(app.buttons["playback.close"].waitForExistence(timeout: 35))
            record("Playing live")
            remote.press(.menu)
            XCTAssertTrue(field.waitForExistence(timeout: 6))
            XCTAssertTrue(field.hasFocus)
            record("Remote back")
        #endif
    }
}
