import XCTest

/// Run only on a disposable simulator with the development loopback servers.
@MainActor
final class PlayerUITests: XCTestCase {
    private func launch(
        fixtures: Bool = true, slow: Bool = false, finishEpisode: Bool = false, jellyfinOnly: Bool = false
    ) throws
        -> XCUIApplication
    {
        #if !targetEnvironment(simulator)
            throw XCTSkip("These checks require the Mac loopback test servers in Simulator.")
        #else
            continueAfterFailure = false
            let app = XCUIApplication()
            if fixtures { app.launchArguments = ["--local-fixtures", "--muted"] }
            if jellyfinOnly { app.launchArguments.append("--jellyfin-only") }
            if slow { app.launchArguments.append("--slow-open") }
            if finishEpisode { app.launchArguments += ["--end-episode", "-playback.autoplay", "YES"] }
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
        func testBrowsePlayer() throws {
            let app = try launch()
            let details = app.buttons["featured.details"].firstMatch
            XCTAssertTrue(details.waitForExistence(timeout: 45))
            details.tap()
            let first = app.buttons["episode.S1 E1"]
            XCTAssertTrue(first.waitForExistence(timeout: 10))
            if !first.isHittable { app.swipeUp() }
            first.tap()
            let picker = app.buttons["playback.browse"]
            XCTAssertTrue(picker.waitForExistence(timeout: 40))
            XCTAssertTrue(picker.wait(for: \.isEnabled, toEqual: true, timeout: 25))
            picker.tap()
            let next = app.buttons["switch.S1 E2"]
            XCTAssertTrue(next.waitForExistence(timeout: 8))
            record("Episode picker")
            let season = app.buttons["switch.season"]
            if season.exists { season.tap() }
            app.buttons["Season 2"].firstMatch.tap()
            XCTAssertTrue(app.buttons["switch.S2 E1"].waitForExistence(timeout: 6))
            if season.exists { season.tap() }
            app.buttons["Season 1"].firstMatch.tap()
            XCTAssertTrue(next.waitForExistence(timeout: 6))
            next.tap()
            let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "S1 E2")).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 25))
            XCTAssertTrue(picker.wait(for: \.isEnabled, toEqual: true, timeout: 25))
            record("Switched episode")
            app.buttons["playback.close"].tap()
            XCTAssertTrue(first.waitForExistence(timeout: 8))
        }

        func testSampleGuide() throws {
            let app = try launch(jellyfinOnly: true)
            XCTAssertTrue(app.buttons["featured.play"].firstMatch.waitForExistence(timeout: 45))
            app.buttons["Live TV"].firstMatch.tap()
            let preview = app.buttons["guide.preview"]
            XCTAssertTrue(preview.waitForExistence(timeout: 10))
            preview.tap()
            let show = app.buttons["show.The High Alps"].firstMatch
            XCTAssertTrue(show.waitForExistence(timeout: 8))
            record("Sample TV Guide")
            show.tap()
            XCTAssertTrue(app.buttons["guide.done"].waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["guide.watch"].exists)
            record("Sample programme")
            app.buttons["guide.done"].tap()
            app.buttons["guide.later"].tap()
            XCTAssertTrue(app.buttons["guide.earlier"].isEnabled)
            app.buttons["guide.now"].tap()
            XCTAssertFalse(app.buttons["guide.earlier"].isEnabled)
            if app.buttons["guide.layout"].exists {
                app.buttons["guide.layout"].tap()
                XCTAssertTrue(show.waitForExistence(timeout: 5))
                record("Guide list")
            }
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 6))
            search.tap()
            search.typeText("Rock")
            XCTAssertTrue(app.buttons["show.Rock & Ice"].firstMatch.waitForExistence(timeout: 8))
            XCTAssertFalse(show.exists)
            record("Programme search")
        }

        func testSchedule() throws {
            let app = try launch()
            XCTAssertTrue(app.buttons["channel.Field One"].waitForExistence(timeout: 45))
            app.buttons["Live TV"].firstMatch.tap()
            let guide = app.buttons["guide.open"]
            XCTAssertTrue(guide.waitForExistence(timeout: 8))
            guide.tap()
            let current = app.buttons["show.Sunday football"]
            XCTAssertTrue(current.waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts["No listings"].exists)
            record("TV Guide")
            app.buttons["guide.later"].tap()
            XCTAssertFalse(current.exists)
            record("Later programmes")
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'show.'")).firstMatch.tap()
            XCTAssertTrue(app.buttons["guide.done"].waitForExistence(timeout: 6))
            XCTAssertFalse(app.buttons["guide.watch"].exists)
            app.buttons["guide.done"].tap()
            app.buttons["guide.now"].tap()
            XCTAssertTrue(current.waitForExistence(timeout: 5))
            current.tap()
            XCTAssertTrue(app.buttons["guide.watch"].waitForExistence(timeout: 6))
            record("On now")
            app.buttons["guide.watch"].tap()
            let picker = app.buttons["playback.browse"]
            XCTAssertTrue(picker.waitForExistence(timeout: 40))
            XCTAssertTrue(picker.wait(for: \.isEnabled, toEqual: true, timeout: 25))
            picker.tap()
            let alpine = app.buttons["switch.Alpine"]
            XCTAssertTrue(alpine.waitForExistence(timeout: 6))
            record("Channel picker")
            alpine.tap()
            XCTAssertTrue(app.staticTexts["Alpine"].waitForExistence(timeout: 25))
            XCTAssertTrue(picker.wait(for: \.isEnabled, toEqual: true, timeout: 25))
            app.buttons["playback.close"].tap()
            XCTAssertTrue(app.buttons["station.Alpine"].waitForExistence(timeout: 6))
            XCTAssertTrue(app.buttons["station.Alpine"].isSelected)
            record("Return to schedule")
        }

        func testNextEpisode() throws {
            let app = try launch(finishEpisode: true)
            let details = app.buttons["featured.details"].firstMatch
            XCTAssertTrue(details.waitForExistence(timeout: 45))
            details.tap()
            let episode = app.buttons["episode.S1 E2"]
            XCTAssertTrue(episode.waitForExistence(timeout: 12))
            if !episode.isHittable { app.swipeUp() }
            episode.tap()
            let cancel = app.buttons["next.cancel"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 45))
            record("Next episode countdown")
            cancel.tap()
            XCTAssertTrue(cancel.waitForNonExistence(timeout: 6))
            let play = app.buttons["next.play"]
            XCTAssertTrue(play.isHittable)
            play.tap()
            let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "S2 E1")).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 25))
            record("Continuing into season two")
            app.buttons["playback.close"].tap()
            XCTAssertTrue(app.buttons["title.play"].waitForExistence(timeout: 8))

            // Repeat without cancelling to exercise the actual timer and transition.
            if !episode.isHittable { app.swipeUp() }
            episode.tap()
            XCTAssertTrue(cancel.waitForExistence(timeout: 45))
            XCTAssertTrue(cancel.waitForNonExistence(timeout: 20))
            XCTAssertTrue(title.waitForExistence(timeout: 25))
            record("Automatic next episode")
            app.buttons["playback.close"].tap()

        }

        func testWatchlist() throws {
            let app = try launch()
            let details = app.buttons["featured.details"].firstMatch
            XCTAssertTrue(details.waitForExistence(timeout: 45))
            record("Personalised Home")
            details.tap()
            let save = app.buttons["title.watchlist"]
            XCTAssertTrue(save.waitForExistence(timeout: 10))
            let previous = save.label
            save.tap()
            let toggled = NSPredicate(format: "label != %@ AND enabled == true", previous)
            XCTAssertTrue(
                app.buttons.matching(identifier: "title.watchlist").matching(toggled).firstMatch.waitForExistence(
                    timeout: 12))
            record("Title and Watchlist")
            app.navigationBars.buttons.firstMatch.tap()
            details.tap()
            XCTAssertTrue(save.waitForExistence(timeout: 8))
            XCTAssertNotEqual(save.label, previous)
            save.tap()
            let restored = NSPredicate(format: "label == %@ AND enabled == true", previous)
            XCTAssertTrue(
                app.buttons.matching(identifier: "title.watchlist").matching(restored).firstMatch.waitForExistence(
                    timeout: 12))
        }

        func testOpening() throws {
            let app = try launch(slow: true)
            XCTAssertTrue(app.buttons["featured.play"].firstMatch.waitForExistence(timeout: 45))
            app.buttons["Library"].firstMatch.tap()
            let folders = app.buttons["library.folders"].firstMatch
            XCTAssertTrue(folders.waitForExistence(timeout: 10))
            folders.tap()
            app.buttons["Shows"].firstMatch.tap()
            let show = app.buttons["North Lake"].firstMatch
            XCTAssertTrue(show.waitForExistence(timeout: 10))
            record("Filtered library")
            show.tap()
            let play = app.buttons["title.play"]
            XCTAssertTrue(play.waitForExistence(timeout: 8))
            play.tap()
            let cancel = app.buttons["playback.cancel"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 8))
            XCTAssertFalse(app.buttons["playback.close"].exists)
            record("Opening episode")
            cancel.tap()
            XCTAssertTrue(play.waitForExistence(timeout: 8))
            XCTAssertTrue(play.isEnabled)
            XCTAssertFalse(cancel.exists)
        }

        func testLibrary() throws {
            let app = try launch()
            XCTAssertTrue(app.buttons["featured.play"].firstMatch.waitForExistence(timeout: 45))
            app.buttons["Library"].firstMatch.tap()
            let movie = app.buttons["Alpine Light"].firstMatch
            XCTAssertTrue(movie.waitForExistence(timeout: 10))
            record("Movies")
            movie.tap()
            XCTAssertTrue(app.buttons["title.play"].waitForExistence(timeout: 10))
            record("Movie details")
            app.navigationBars.buttons.firstMatch.tap()
            app.buttons["TV Shows"].firstMatch.tap()
            let series = app.buttons["North Lake"].firstMatch
            XCTAssertTrue(series.waitForExistence(timeout: 8))
            record("TV Shows")
            series.tap()
            XCTAssertTrue(app.buttons["episode.S1 E1"].waitForExistence(timeout: 10))
            let next = app.buttons["episode.S1 E2"]
            XCTAssertTrue(next.waitForExistence(timeout: 8))
            record("Season and episodes")
            if app.buttons["season.picker"].exists {
                app.buttons["season.picker"].tap()
                app.buttons["Season 2"].firstMatch.tap()
                XCTAssertTrue(app.buttons["episode.S2 E1"].waitForExistence(timeout: 6))
                record("Second season")
                app.buttons["season.picker"].tap()
                app.buttons["Season 1"].firstMatch.tap()
            }
            if !next.isHittable { app.swipeUp() }
            next.tap()
            let close = app.buttons["playback.close"]
            XCTAssertTrue(close.waitForExistence(timeout: 45))
            record("Episode player")
            close.tap()
            XCTAssertTrue(next.waitForExistence(timeout: 8))
            record("Return to season")
        }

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
