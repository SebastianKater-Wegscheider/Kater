import XCTest

/// Run only on a disposable simulator with the development loopback servers.
@MainActor
final class PlayerUITests: XCTestCase {
    private func launch(
        fixtures: Bool = true, slow: Bool = false, finishEpisode: Bool = false, jellyfinOnly: Bool = false,
        live: Bool = false, quickConnect: Bool = false, english: Bool = false
    ) throws
        -> XCUIApplication
    {
        #if !targetEnvironment(simulator)
            throw XCTSkip("These checks require the Mac loopback test servers in Simulator.")
        #else
            continueAfterFailure = false
            #if os(iOS)
                if XCUIDevice.shared.orientation.isLandscape { XCUIDevice.shared.orientation = .portrait }
            #endif
            let app = XCUIApplication()
            if fixtures { app.launchArguments = ["--local-fixtures", "--muted"] }
            if !fixtures { app.launchArguments += ["-setup.hasConnectedSource", "NO"] }
            if english { app.launchArguments += ["-AppleLanguages", "(de)", "-language.interface", "en"] }
            if live { app.launchArguments.append("--live-tab") }
            if quickConnect { app.launchArguments.append("--quick-connect-fixture") }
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

    func testRejectedPlayback() throws {
        #if !targetEnvironment(simulator)
            throw XCTSkip("Use an isolated simulator.")
        #else
            continueAfterFailure = false
            let app = XCUIApplication()
            func contains(_ label: String) -> XCUIElement {
                app.descendants(matching: .any).matching(
                    NSPredicate(format: "label CONTAINS[c] %@ OR value == %@", label, label)).firstMatch
            }
            for german in [false, true] {
                for source in ["Emby", "Plex", "Jellyfin", "Removed", "File", "Network"] {
                    let name = (german ? "DE " : "EN ") + source
                    app.launchArguments = ["--rejected-playback", source, "-AppleLanguages", german ? "(en)" : "(de)",
                                           "-language.interface", german ? "de" : "en"]
                    let port = ProcessInfo.processInfo.environment["KATER_RENEW_PORT"]
                    let retry = source == "Emby" && !german && port != nil
                    app.launchEnvironment["KATER_RENEW_PORT"] = retry ? port : nil
                    app.launch()
                    let signIn = app.buttons["playback.signIn"].firstMatch
                    let signInTitle = german ? "Erneut anmelden" : "Sign In Again"
                    let back = app.buttons[german ? "Zurück" : "Back"].firstMatch
                    XCTAssertTrue(back.waitForExistence(timeout: 38))
                    record(name + " rejection")
                    let file = source == "File" || source == "Network"
                    if file || source == "Removed" {
                        XCTAssertFalse(signIn.exists)
                        if file {
                            let retry = app.buttons[german ? "Erneut versuchen" : "Try Again"].firstMatch
                            XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 5))
                        }
                        let text = file ? (german ? "Zugriff verweigert" : "Access denied")
                            : (german ? "Verbindung ist nicht mehr verfügbar" : "connection is no longer available")
                        XCTAssertTrue(contains(text).exists)
                        #if os(iOS)
                            if source == "File" {
                                // The dark player can present over a light system appearance.
                                let title = german ? "Wiedergabebericht" : "Playback Report"
                                let report = app.buttons[title].firstMatch
                                let bar = app.navigationBars[title].firstMatch
                                report.tap()
                                XCTAssertTrue(bar.waitForExistence(timeout: 8))
                                record(name + " report")
                                let copy = app.buttons[german ? "Bericht kopieren" : "Copy Report"].firstMatch
                                for _ in 0..<8 where !copy.isHittable { app.swipeUp() }
                                XCTAssertTrue(copy.isHittable)
                                copy.tap()
                                XCTAssertTrue(app.buttons[german ? "Kopiert" : "Copied"].firstMatch.waitForExistence(timeout: 5))
                                record(name + " copied")
                                bar.buttons[german ? "Fertig" : "Done"].firstMatch.tap()
                                XCTAssertTrue(bar.waitForNonExistence(timeout: 8))
                                XCTAssertTrue(report.wait(for: \.isHittable, toEqual: true, timeout: 5))
                                XCTAssertTrue(contains(text).exists)
                            }
                        #endif
                    } else {
                        XCTAssertTrue(signIn.exists)
                        XCTAssertEqual(signIn.label, signInTitle)
                        #if os(tvOS)
                            if !signIn.hasFocus { XCUIRemote.shared.press(.right) }
                            record(name + " focus")
                            XCTAssertTrue(signIn.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                            XCUIRemote.shared.press(.select)
                        #else
                            signIn.tap()
                        #endif
                        XCTAssertTrue(contains("Robin").waitForExistence(timeout: 12))
                        if source == "Plex" {
                            XCTAssertTrue(contains("Valley").exists)
                        } else {
                            for (id, value) in [("renewal.server", "Valley"), ("renewal.username", "Robin")] {
                                let row = app.descendants(matching: .any).matching(identifier: id).allElementsBoundByIndex
                                let values = row.map { $0.label + " " + ($0.value as? String ?? "") }
                                XCTAssertTrue(values.contains { $0.contains(value) }, "\(id) \(values)")
                            }
                        }
                        let action = switch source {
                        case "Plex": german ? "Plex-Code abrufen" : "Get Plex Code"
                        case "Emby": german ? "Emby Connect verwenden" : "Use Emby Connect"
                        default: german ? "Quick Connect verwenden" : "Use Quick Connect"
                        }
                        XCTAssertTrue(app.buttons[action].firstMatch.exists)
                        #if os(tvOS)
                            let heading = app.staticTexts["setup.title"].firstMatch
                            XCTAssertEqual(heading.label, source)
                            XCTAssertTrue(app.frame.contains(heading.frame))
                        #endif
                        record(name + " destination")
                        #if os(iOS)
                            if retry {
                                let submit = app.buttons["Sign In"].firstMatch
                                submit.tap()
                                let cancel = app.buttons["Cancel"].firstMatch
                                XCTAssertTrue(cancel.waitForExistence(timeout: 5))
                                cancel.tap()
                                XCTAssertTrue(submit.waitForExistence(timeout: 6))
                                submit.tap()
                                XCTAssertTrue(contains("check your account with the provider").waitForExistence(timeout: 8))
                                XCTAssertTrue(contains("Valley").exists)
                                record("Emby retry")
                            }
                        #endif
                    }
                    #if os(tvOS)
                        XCUIRemote.shared.press(.menu)
                    #else
                        back.tap()
                    #endif
                    XCTAssertTrue(back.waitForNonExistence(timeout: 10))
                    record(name + " return")
                    XCTAssertFalse(contains("Robin").exists)
                    if !file && source != "Removed" {
                        let notice = german ? "Erneut bei Valley anmelden" : "Sign in again to Valley"
                        XCTAssertTrue(contains(notice).waitForExistence(timeout: 10))
                        XCTAssertFalse(contains(german ? "Erneut bei Cliffs anmelden" : "Sign in again to Cliffs").exists)
                        #if os(iOS)
                            app.buttons[signInTitle].firstMatch.tap()
                            XCTAssertTrue(contains("Robin").waitForExistence(timeout: 10))
                            back.tap()
                            XCTAssertTrue(back.waitForNonExistence(timeout: 8))
                        #endif
                    }
                    app.terminate()
                }
            }
        #endif
    }

    #if os(tvOS)
        func testFirstConnectionFocus() throws {
            #if !targetEnvironment(simulator)
                throw XCTSkip("Use an empty simulator for first launch.")
            #else
                continueAfterFailure = false
                let app = XCUIApplication()
                let remote = XCUIRemote.shared
                for german in [true, false] {
                    let language = german ? "de" : "en"
                    app.launchArguments = ["-setup.hasConnectedSource", "NO", "-AppleLanguages", german ? "(en)" : "(de)",
                                           "-language.interface", language]
                    app.launch()
                    XCTAssertTrue(app.staticTexts["welcome.introduction"].firstMatch.waitForExistence(timeout: 45))
                    let focus = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
                    for name in ["Jellyfin", "Emby", "Plex", "Audiobookshelf", "M3U", "Xtream Codes"] {
                        let prefix = language + " " + name
                        let row = app.buttons[name == "Audiobookshelf" ? "listening.source" : "welcome." + name].firstMatch
                        XCTAssertTrue(row.wait(for: \.hasFocus, toEqual: true, timeout: 8), name)
                        remote.press(.select)
                        let back = app.buttons[name == "Audiobookshelf" ? "listening.close" : german ? "Zurück" : "Back"].firstMatch
                        XCTAssertTrue(back.waitForExistence(timeout: 12), name)
                        XCTAssertTrue(focus.waitForExistence(timeout: 6))
                        let title = app.staticTexts["setup.title"].firstMatch
                        XCTAssertTrue(title.waitForExistence(timeout: 5))
                        XCTAssertTrue(title.label.contains(name), title.label)
                        XCTAssertLessThan(title.frame.maxY, focus.frame.minY)
                        let first = focus.label
                        record(prefix + " first")
                        var count = 0
                        while !back.hasFocus && focus.label != back.label && count < 10 {
                            remote.press(.down)
                            count += 1
                        }
                        record(prefix + " last")
                        XCTAssertGreaterThan(count, 0)
                        XCTAssertTrue(back.hasFocus || focus.label == back.label, name)
                        XCTAssertTrue(app.frame.contains(focus.frame), name)
                        for _ in 0..<count { remote.press(.up) }
                        XCTAssertTrue(focus.wait(for: \.label, toEqual: first, timeout: 4), name)
                        record(prefix + " up")
                        if german {
                            remote.press(.menu)
                        } else {
                            for _ in 0..<count { remote.press(.down) }
                            XCTAssertTrue(back.hasFocus || focus.label == back.label, name)
                            remote.press(.select)
                        }
                        XCTAssertTrue(row.wait(for: \.hasFocus, toEqual: true, timeout: 8), name)
                        record(prefix + " return")
                        remote.press(.down)
                    }
                    app.terminate()

                    app.launchArguments.append("--invalid-setup-address")
                    app.launch()
                    let jellyfin = app.buttons["welcome.Jellyfin"].firstMatch
                    XCTAssertTrue(jellyfin.wait(for: \.hasFocus, toEqual: true, timeout: 45))
                    remote.press(.select)
                    let next = app.buttons["setup.continue"].firstMatch
                    XCTAssertTrue(next.waitForExistence(timeout: 8))
                    if !next.hasFocus && focus.label != next.label { remote.press(.down) }
                    let error = app.staticTexts[german ? "Prüfe die vollständige HTTP- oder HTTPS-Adresse."
                        : "Check the full HTTP or HTTPS address."].firstMatch
                    for _ in 0..<2 {
                        XCTAssertTrue(next.hasFocus || focus.label == next.label, focus.label)
                        remote.press(.select)
                        XCTAssertTrue(error.waitForExistence(timeout: 5))
                        XCTAssertTrue(app.frame.contains(error.frame))
                    }
                    record(language + " invalid address")
                    remote.press(.menu)
                    XCTAssertTrue(jellyfin.wait(for: \.hasFocus, toEqual: true, timeout: 8))
                    app.terminate()
                }
            #endif
        }

        func testFirstConnectionChoices() throws {
            #if !targetEnvironment(simulator)
                throw XCTSkip("Use an empty simulator for first launch.")
            #else
                continueAfterFailure = false
                let app = XCUIApplication()
                app.launchArguments = ["-setup.hasConnectedSource", "NO", "-AppleLanguages", "(en)", "-language.interface", "de"]
                app.launch()
                let remote = XCUIRemote.shared
                let intro = app.staticTexts["welcome.introduction"].firstMatch
                XCTAssertTrue(intro.waitForExistence(timeout: 35))
                XCTAssertEqual(intro.label, "Wähle deinen Medienserver oder richte Live-TV ein.")
                let choices: [(String, XCUIElement)] = [
                    ("Jellyfin", app.textFields["source.server"]),
                    ("Emby", app.buttons["Emby Connect verwenden"]),
                    ("Plex", app.buttons["Plex-Code abrufen"]),
                    ("Audiobookshelf", app.textFields["listening.address"]),
                    ("M3U", app.secureTextFields["Playlist-URL"]),
                    ("Xtream Codes", app.secureTextFields["source.password"]),
                ]
                for (name, destination) in choices {
                    let row = app.buttons[name == "Audiobookshelf" ? "listening.source" : "welcome." + name].firstMatch
                    XCTAssertTrue(row.wait(for: \.hasFocus, toEqual: true, timeout: 10), name)
                    record("First connection – " + name)
                    remote.press(.select)
                    XCTAssertTrue(destination.firstMatch.waitForExistence(timeout: 12), name)
                    record("Connection form – " + name)
                    remote.press(.menu)
                    XCTAssertTrue(row.wait(for: \.hasFocus, toEqual: true, timeout: 10), name)
                    remote.press(.down)
                }
                let privacy = app.buttons["privacy.open"].firstMatch
                XCTAssertTrue(privacy.wait(for: \.hasFocus, toEqual: true, timeout: 8))
                XCTAssertEqual(privacy.label, "Datenschutz")
                record("Privacy before sign-in")
                remote.press(.select)
                XCTAssertTrue(app.descendants(matching: .any)["privacy.sections"].firstMatch.waitForExistence(timeout: 18))
                remote.press(.menu)
                XCTAssertTrue(privacy.wait(for: \.hasFocus, toEqual: true, timeout: 8))
                for (name, _) in choices.reversed() {
                    remote.press(.up)
                    XCTAssertTrue(app.buttons[name == "Audiobookshelf" ? "listening.source" : "welcome." + name].firstMatch.wait(for: \.hasFocus, toEqual: true, timeout: 8), name)
                }
            #endif
        }

        func testOfflineCredits() throws {
            let app = try launch(fixtures: false)
            let remote = XCUIRemote.shared
            let privacy = app.buttons["privacy.open"].firstMatch
            XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 45))
            for _ in 0..<12 {
                if privacy.exists && privacy.hasFocus { break }
                remote.press(.down)
            }
            XCTAssertTrue(privacy.hasFocus)
            remote.press(.select)
            let license = app.buttons["credits.kater"].firstMatch
            XCTAssertTrue(app.descendants(matching: .any)["privacy.sections"].firstMatch.waitForExistence(timeout: 18))
            let cell = app.cells.containing(.button, identifier: "credits.kater").firstMatch
            func onLicense() -> Bool {
                (license.exists && license.hasFocus) || (cell.exists && cell.hasFocus)
            }
            for _ in 0..<24 {
                if onLicense() { break }
                remote.press(.down)
            }
            record("TV credits")
            XCTAssertTrue(onLicense())
            XCTAssertTrue(app.descendants(matching: .any)["credits.trakt"].firstMatch.exists)
            remote.press(.select)
            let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Mozilla Public License Version 2.0")).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 8))
            record("TV source licence")
            let initialY = title.frame.minY
            for _ in 0..<7 { remote.press(.down) }
            record("TV reading")
            XCTAssertTrue(!title.exists || title.frame.minY < initialY - 100)
            remote.press(.up)
            remote.press(.menu)
            XCTAssertTrue(license.waitForExistence(timeout: 8))
            XCTAssertTrue(onLicense())
            remote.press(.menu)
            XCTAssertTrue(privacy.wait(for: \.hasFocus, toEqual: true, timeout: 8))
        }
    #endif

    #if os(iOS)
        func testOfflineCredits() throws {
            let app = try launch(fixtures: false)
            let privacy = app.buttons["privacy.open"].firstMatch
            XCTAssertTrue(privacy.waitForExistence(timeout: 35))
            if !privacy.isHittable { app.swipeUp() }
            privacy.tap()
            for id in ["privacy.policy", "privacy.source"] {
                XCTAssertTrue(app.descendants(matching: .any)[id].firstMatch.waitForExistence(timeout: 8))
            }
            record("Privacy and source")
            let license = app.buttons["credits.kater"].firstMatch
            for _ in 0..<8 {
                if license.exists && license.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(license.isHittable)
            XCTAssertTrue(app.staticTexts["credits.trakt"].firstMatch.exists)
            XCTAssertTrue(app.descendants(matching: .any)["credits.tmdb"].firstMatch.exists)
            record("Offline credits")
            license.tap()
            let title = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Mozilla Public License Version 2.0")).firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 8))
            record("Source licence")
            // The first button across all navigation bars can be the gear behind the sheet.
            let document = app.navigationBars["Kater · MPL 2.0"].firstMatch
            let back = document.buttons.firstMatch
            XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 8))
            back.tap()
            XCTAssertTrue(document.waitForNonExistence(timeout: 8))
            XCTAssertTrue(license.wait(for: \.isHittable, toEqual: true, timeout: 8))
        }

        func testScrubControls() throws {
            let app = try launch(jellyfinOnly: true)
            let resume = app.buttons["featured.play"].firstMatch
            XCTAssertTrue(resume.waitForExistence(timeout: 45))
            resume.tap()
            let toggle = app.buttons["playback.toggle"]
            let close = app.buttons["playback.close"]
            let timeline = app.sliders["playback.timeline"]
            if UIDevice.current.userInterfaceIdiom == .phone {
                // Portrait controls remain outside the video throughout playback.
                XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 35))
                XCTAssertTrue(timeline.waitForExistence(timeout: 8))
                XCTAssertGreaterThan(timeline.frame.minY, app.windows.firstMatch.frame.midY)
            } else {
                // Start the iPad gesture on a fresh auto-hide interval.
                if toggle.waitForExistence(timeout: 8) {
                    XCTAssertTrue(toggle.waitForNonExistence(timeout: 12))
                }
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.34)).tap()
                XCTAssertTrue(toggle.waitForExistence(timeout: 15))
            }
            toggle.tap()
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))
            XCTAssertTrue(timeline.wait(for: \.isHittable, toEqual: true, timeout: 8))
            let original = timeline.normalizedSliderPosition
            let target: CGFloat = original > 0.5 ? 0.25 : 0.72
            timeline.adjust(toNormalizedSliderPosition: target)
            XCTAssertTrue(toggle.isHittable && close.isHittable)
            XCTAssertEqual(timeline.normalizedSliderPosition, target, accuracy: 0.08)
            defer { XCUIDevice.shared.orientation = .portrait }
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(timeline.wait(for: \.isHittable, toEqual: true, timeout: 10))
            timeline.adjust(toNormalizedSliderPosition: 0.45)
            XCTAssertTrue(toggle.isHittable && close.isHittable)
            toggle.tap()
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 8))
            toggle.tap()
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 10))
        }

        func testGlassPlayer() throws {
            let app = try launch()
            let resume = app.buttons["featured.play"].firstMatch
            XCTAssertTrue(resume.waitForExistence(timeout: 45))
            resume.tap()
            let tracks = app.buttons["playback.tracks"]
            let close = app.buttons["playback.close"]
            let toggle = app.buttons["playback.toggle"]
            XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 45))
            toggle.tap()
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))
            XCTAssertTrue(close.isHittable && tracks.isHittable)
            XCTAssertFalse(app.navigationBars.firstMatch.exists && app.navigationBars.firstMatch.isHittable)
            record("Glass player")
            defer { XCUIDevice.shared.orientation = .portrait }
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(tracks.wait(for: \.isHittable, toEqual: true, timeout: 8))
            record("Landscape controls")
            // UIKit menu actions expose the actual media label to VoiceOver.
            for language in ["English", "German"] {
                tracks.tap()
                let option = app.buttons.matching(
                    NSPredicate(
                        format: "label BEGINSWITH[c] %@ AND label CONTAINS[c] 'AAC'", language
                    )
                ).firstMatch
                XCTAssertTrue(option.waitForExistence(timeout: 10))
                record("Audio choices " + language)
                let expected = option.label
                option.tap()
                XCTAssertTrue(tracks.waitForExistence(timeout: 25))
                XCTAssertTrue(tracks.wait(for: \.isEnabled, toEqual: true, timeout: 25))
                XCTAssertEqual(tracks.value as? String, expected)
                XCTAssertEqual(toggle.label, "Play")
            }
            close.tap()
            XCTAssertTrue(resume.wait(for: \.isHittable, toEqual: true, timeout: 8))
            XCTAssertTrue(resume.isEnabled)
        }

        func testHeroNavigation() throws {
            let app = try launch(jellyfinOnly: true)
            let card = app.buttons["featured.details"].firstMatch
            let play = app.buttons["featured.play"].firstMatch
            let dots = app.pageIndicators["highlight.pages"].firstMatch
            XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 45))
            XCTAssertTrue(dots.waitForExistence(timeout: 12))
            XCTAssertFalse(app.buttons["highlight.next"].exists)
            XCTAssertTrue(card.frame.contains(play.frame))
            XCTAssertGreaterThanOrEqual(dots.frame.minY, card.frame.maxY - 1)
            let bounds = card.frame
            let playY = play.frame.midY
            let first = card.label
            record("Home highlights")
            card.swipeLeft()
            // iOS can keep the neighbouring page in the accessibility tree after paging.
            func visibleButton(_ identifier: String) throws -> XCUIElement {
                let buttons = app.buttons.matching(identifier: identifier).allElementsBoundByIndex
                return try XCTUnwrap(buttons.first { bounds.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) })
            }
            let nextCard = try visibleButton("featured.details")
            XCTAssertTrue(nextCard.wait(for: \.isHittable, toEqual: true, timeout: 10))
            let second = nextCard.label
            XCTAssertNotEqual(second, first)
            XCTAssertEqual(nextCard.frame.minY, bounds.minY, accuracy: 1)
            XCTAssertEqual(try visibleButton("featured.play").frame.midY, playY, accuracy: 1)
            record("Second highlight")

            // An artwork tap and a title tap both navigate. Returning retains the page.
            for y in [0.2, 0.56] {
                try visibleButton("featured.details").coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: y)).tap()
                XCTAssertTrue(app.buttons["title.play"].firstMatch.waitForExistence(timeout: 12))
                XCTAssertFalse(app.buttons["playback.close"].exists)
                app.navigationBars.buttons.firstMatch.tap()
                XCTAssertTrue(dots.waitForExistence(timeout: 10))
                XCTAssertEqual(try visibleButton("featured.details").label, second)
            }
            try visibleButton("featured.details").swipeRight()
            XCTAssertEqual(try visibleButton("featured.details").label, first)
            try visibleButton("featured.play").tap()
            let close = app.buttons["playback.close"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 35))
            XCTAssertFalse(app.buttons["title.play"].exists)
            close.tap()
        }

        func testDiscovery() throws {
            let app = try launch()
            XCTAssertTrue(app.buttons["featured.play"].firstMatch.waitForExistence(timeout: 45))
            app.buttons["Library"].firstMatch.tap()
            let menu = app.buttons["library.sort"]
            XCTAssertTrue(menu.waitForExistence(timeout: 8))
            menu.tap()
            XCTAssertTrue(app.buttons["Genre"].firstMatch.waitForExistence(timeout: 8))
            record("Library filters")
            app.buttons["Genre"].firstMatch.tap()
            let genre = app.buttons["Drama"].firstMatch
            XCTAssertTrue(genre.waitForExistence(timeout: 10))
            genre.tap()
            XCTAssertTrue(menu.wait(for: \.isHittable, toEqual: true, timeout: 10))
            menu.tap()
            app.buttons["Clear filters"].firstMatch.tap()
            app.buttons["Search"].firstMatch.tap()
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 10))
            search.tap()
            search.typeText("Weekend review\n")
            let result = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS[c] %@", "Weekend review")
            ).firstMatch
            XCTAssertTrue(result.waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts["Programmes"].waitForExistence(timeout: 8))
            record("Future programme results")
        }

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
            XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 45))
            record("Episode controls")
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
            let app = try launch(english: true)
            let live = app.buttons["Live TV"].firstMatch
            XCTAssertTrue(live.wait(for: \.isHittable, toEqual: true, timeout: 45))
            live.tap()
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
            let inline = UIDevice.current.userInterfaceIdiom == .phone
            let picker = app.buttons[inline ? "playback.toggle" : "playback.browse"]
            XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 40))
            if !inline { picker.tap() }
            let alpine = app.buttons[inline ? "portrait.channel.Alpine" : "switch.Alpine"]
            XCTAssertTrue(alpine.waitForExistence(timeout: 6))
            if inline { revealStation(alpine, in: app) }
            record("Channel picker")
            alpine.tap()
            XCTAssertTrue(liveTitle("Alpine", in: app).waitForExistence(timeout: 25))
            XCTAssertTrue(picker.wait(for: \.isEnabled, toEqual: true, timeout: 25))
            let close = app.buttons["playback.close"]
            XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 8))
            XCTAssertLessThan(close.frame.midX, app.frame.width * 0.3)
            close.tap()
            let station = app.buttons["station.Alpine"]
            XCTAssertTrue(station.wait(for: \.isSelected, toEqual: true, timeout: 8))
            XCTAssertTrue(station.isEnabled && station.isHittable)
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
            let more = app.buttons["title.more"].firstMatch
            let save = app.buttons["title.watchlist"].firstMatch
            let versions = app.buttons["title.versions"].firstMatch
            func openMenu() {
                XCTAssertTrue(more.wait(for: \.isHittable, toEqual: true, timeout: 10))
                XCTAssertFalse(versions.exists)
                more.tap()
                XCTAssertTrue(save.waitForExistence(timeout: 8))
                XCTAssertTrue(versions.exists)
            }
            openMenu()
            record("Title options")
            let previous = save.label
            save.tap()
            XCTAssertTrue(save.waitForNonExistence(timeout: 5))
            app.navigationBars.buttons.firstMatch.tap()
            details.tap()
            openMenu()
            XCTAssertNotEqual(save.label, previous)
            save.tap()
            XCTAssertTrue(save.waitForNonExistence(timeout: 5))
            openMenu()
            XCTAssertEqual(save.label, previous)
            versions.tap()
            XCTAssertTrue(app.navigationBars["Sources & Versions"].firstMatch.waitForExistence(timeout: 10))
            record("Versions from title options")
            app.buttons["Done"].firstMatch.tap()
            XCTAssertTrue(more.wait(for: \.isHittable, toEqual: true, timeout: 10))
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
            XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 45))
            record("Episode player")
            close.tap()
            XCTAssertTrue(next.waitForExistence(timeout: 8))
            record("Return to season")
        }

        func testSearchPrioritisesLibrary() throws {
            let app = try launch()
            XCTAssertTrue(app.buttons["featured.play"].firstMatch.waitForExistence(timeout: 45))
            app.buttons["Search"].firstMatch.tap()
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 10))
            search.tap()
            search.typeText("alpine\n")

            let movie = app.buttons["Alpine Light"].firstMatch
            let channel = app.buttons["channel.Alpine"].firstMatch
            XCTAssertTrue(movie.waitForExistence(timeout: 10))
            XCTAssertTrue(channel.waitForExistence(timeout: 10))
            XCTAssertLessThan(movie.frame.minY, channel.frame.minY)
            record("Library before Live TV")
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
            let star = app.buttons["Add Field One to favourites"].firstMatch
            XCTAssertTrue(star.waitForExistence(timeout: 8))
            star.tap()
            XCTAssertTrue(app.buttons["Remove Field One from favourites"].waitForExistence(timeout: 8))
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

    #if os(iOS)
        private func openJellyfin(in app: XCUIApplication) {
            let media = app.buttons["welcome.media"].firstMatch
            let direct = app.buttons["welcome.Jellyfin"].firstMatch
            XCTAssertTrue(app.staticTexts["welcome.introduction"].waitForExistence(timeout: 15))
            if media.exists {
                media.tap()
                let jellyfin = app.buttons["Jellyfin"].firstMatch
                XCTAssertTrue(jellyfin.waitForExistence(timeout: 8))
                jellyfin.tap()
            } else {
                direct.tap()
            }
        }
    #endif

    func testQuickConnect() throws {
        let app = try launch(fixtures: false, quickConnect: true)
        let quick = app.buttons["quickConnect.start"].firstMatch
        #if os(iOS)
            openJellyfin(in: app)
            let server = app.textFields["source.server"].firstMatch
            XCTAssertTrue(server.waitForExistence(timeout: 8))
            XCTAssertEqual(server.value as? String, "http://127.0.0.1:18792")
            XCTAssertFalse(quick.exists)
            record("Library address")
            app.buttons["setup.continue"].tap()
            XCTAssertTrue(quick.wait(for: \.isHittable, toEqual: true, timeout: 12))
            quick.tap()
            let code = app.staticTexts["quickConnect.code"].firstMatch
            XCTAssertTrue(code.waitForExistence(timeout: 30))
            XCTAssertEqual(code.label.filter(\.isNumber).count, 6)
            app.buttons["quickConnect.cancel"].firstMatch.tap()
            XCTAssertTrue(quick.waitForExistence(timeout: 6))
            XCTAssertTrue(app.secureTextFields["source.password"].firstMatch.exists)
            XCTAssertFalse(code.exists)
        #elseif os(tvOS)
            let jellyfin = app.buttons["welcome.Jellyfin"].firstMatch
            XCTAssertTrue(jellyfin.wait(for: \.hasFocus, toEqual: true, timeout: 15))
            XCUIRemote.shared.press(.select)
            XCTAssertTrue(app.textFields["source.server"].firstMatch.waitForExistence(timeout: 8))
            XCTAssertFalse(app.buttons["setup.continue"].isEnabled)
            XCTAssertFalse(quick.exists)
        #endif
    }

    #if os(iOS) && targetEnvironment(simulator)
        /// Requires the disposable provider started by check-simulator.py.
        func testXtreamRecovery() async throws {
            continueAfterFailure = false
            guard let value = ProcessInfo.processInfo.environment["KATER_IMPORT_PORT"] else {
                throw XCTSkip("Use scripts/check-simulator.py with --only testXtreamRecovery for a temporary provider.")
            }
            let port = try XCTUnwrap(UInt16(value))
            let base = "http://127.0.0.1:\(port)"
            let german = UIDevice.current.userInterfaceIdiom == .pad
            let app = XCUIApplication()
            app.launchArguments = [
                "-setup.hasConnectedSource", "NO", "-AppleLanguages", german ? "(en)" : "(de)",
                "-language.interface", german ? "de" : "en",
            ]
            app.launch()
            let live = app.buttons["welcome.live"].firstMatch
            XCTAssertTrue(live.wait(for: \.isHittable, toEqual: true, timeout: 45))
            live.tap()
            app.buttons["Xtream Codes"].firstMatch.tap()

            let address = app.textFields["source.server"].firstMatch
            let username = app.textFields[german ? "Benutzername" : "Username"].firstMatch
            let password = app.secureTextFields["source.password"].firstMatch
            let remember = app.switches[german ? "Auf diesem Gerät merken" : "Remember on this device"].firstMatch
            let connect = app.buttons[german ? "Verbinden" : "Connect"].firstMatch
            let cancel = app.buttons[german ? "Abbrechen" : "Cancel"].firstMatch
            let error = app.staticTexts[german
                ? "Diese Quelle ist nicht erreichbar. Prüfe die Verbindung und versuche es erneut."
                : "Can’t reach this source. Check the connection and try again."].firstMatch

            XCTAssertTrue(address.wait(for: \.isHittable, toEqual: true, timeout: 10))
            address.tap()
            address.typeText(base)
            username.tap()
            username.typeText("recovery")
            password.tap()
            // Some iOS runtimes offer to generate a password for adjacent secure fields.
            let suggestion = app.buttons["GenerateStrongPasswordButton"].firstMatch
            if suggestion.waitForExistence(timeout: 5) {
                let dismiss = app.buttons["xmark"].firstMatch
                // The system can expose the close button before its presentation finishes.
                for _ in 0..<2 where suggestion.exists {
                    XCTAssertTrue(dismiss.wait(for: \.isHittable, toEqual: true, timeout: 5))
                    dismiss.tap()
                    if suggestion.waitForNonExistence(timeout: 3) { break }
                }
                XCTAssertFalse(suggestion.exists)
            }
            password.typeText("demo\n")
            remember.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()

            func checkForm() {
                XCTAssertTrue(connect.wait(for: \.isHittable, toEqual: true, timeout: 10))
                XCTAssertTrue(connect.isEnabled)
                XCTAssertEqual(address.value as? String, base)
                XCTAssertEqual(username.value as? String, "recovery")
                XCTAssertEqual(remember.value as? String, "0")
                XCTAssertFalse(cancel.exists)
            }

            // The first lineup request fails. Retry without re-entering any details.
            checkForm()
            record("Xtream form")
            connect.tap()
            XCTAssertTrue(error.waitForExistence(timeout: 10))
            checkForm()
            record("Xtream provider unavailable")

            // Synchronize with the held guide request rather than guessing when to cancel.
            connect.tap()
            let status = try XCTUnwrap(URL(string: base + "/waiting"))
            let (data, _) = try await URLSession.shared.data(from: status)
            XCTAssertTrue(try JSONDecoder().decode(Bool.self, from: data))
            XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertFalse(error.exists)
            record("Xtream guide pending")
            cancel.tap()
            checkForm()
            XCTAssertFalse(error.exists)
            record("Xtream cancelled")

            // The provider requires the original password on every attempt.
            connect.tap()
            let tab = app.buttons[german ? "Live-TV" : "Live TV"].firstMatch
            XCTAssertTrue(tab.wait(for: \.isHittable, toEqual: true, timeout: 20))
            tab.tap()
            XCTAssertTrue(app.buttons["channel.Alpine"].firstMatch.waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["channel.Field One"].firstMatch.exists)
            record("Xtream recovered lineup")
        }
    #endif

    func testWelcome() throws {
        // This journey asserts English validation messages and button titles.
        let app = try launch(fixtures: false, english: true)
        XCTAssertTrue(app.staticTexts["welcome.introduction"].waitForExistence(timeout: 15))
        record("First launch")
        #if os(iOS)
            openJellyfin(in: app)
            let next = app.buttons["setup.continue"]
            XCTAssertTrue(next.waitForExistence(timeout: 8))
            XCTAssertFalse(next.isEnabled)
            let address = app.textFields["source.server"].firstMatch
            address.tap()
            address.typeText("example.invalid")
            next.tap()
            XCTAssertTrue(app.staticTexts["Check the full HTTP or HTTPS address."].waitForExistence(timeout: 4))
            XCTAssertFalse(app.secureTextFields["source.password"].exists)
            app.buttons["Back"].firstMatch.tap()
            let live = app.buttons["welcome.live"]
            XCTAssertTrue(live.wait(for: \.isHittable, toEqual: true, timeout: 8))
            live.tap()
            let playlist = app.buttons["M3U playlist"].firstMatch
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
            XCTAssertTrue(field.waitForNonExistence(timeout: 8))
            let liveTab = app.buttons["Live TV"].firstMatch
            XCTAssertTrue(liveTab.wait(for: \.isHittable, toEqual: true, timeout: 12))
            XCTAssertFalse(app.buttons["channel.Field One"].exists)
            record("Playlist alone")
            liveTab.tap()
            XCTAssertTrue(app.buttons["channel.Field One"].waitForExistence(timeout: 12))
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
            let subtitles = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'SUBRIP'")).firstMatch
            XCTAssertTrue(subtitles.waitForExistence(timeout: 6))
            record("Audio and subtitles")
            subtitles.tap()
            XCTAssertTrue(app.staticTexts["Back at the lake"].waitForExistence(timeout: 20))
            record("Episode with captions")
            app.buttons["playback.close"].tap()
        #elseif os(tvOS)
            let remote = XCUIRemote.shared
            if !resume.hasFocus { remote.press(.right) }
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

    #if os(tvOS) && targetEnvironment(simulator)
        private func openSettingsFromEmptyHome(_ app: XCUIApplication) {
            let remote = XCUIRemote.shared
            let navigation = app.buttons["home.navigation"].firstMatch
            XCTAssertTrue(navigation.wait(for: \.hasFocus, toEqual: true, timeout: 45))
            record("TV Home without favourites")
            remote.press(.menu)
            XCTAssertTrue(navigation.waitForNonExistence(timeout: 5))
            XCTAssertEqual(app.state, .runningForeground)
            for _ in 0..<5 { remote.press(.down) }
            remote.press(.select)
        }

        func testRemoteSavedConnection() throws {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = ["--lineup-fixture", "-AppleLanguages", "(de)", "-language.interface", "en"]
            app.launch()
            let remote = XCUIRemote.shared
            let home = app.buttons["tv.homeSettings"].firstMatch
            openSettingsFromEmptyHome(app)
            XCTAssertTrue(home.waitForExistence(timeout: 8))
            func move(to element: XCUIElement, steps: Int = 6) {
                XCTAssertTrue(element.waitForExistence(timeout: 10))
                // A form can already expose its cells while the sheet is still
                // moving. Let the remote finish each focus change before the next.
                for _ in 0..<steps where !element.hasFocus {
                    remote.press(.down)
                    if element.wait(for: \.hasFocus, toEqual: true, timeout: 0.6) { return }
                }
                XCTAssertTrue(element.wait(for: \.hasFocus, toEqual: true, timeout: 5), element.description)
            }
            let source = app.cells.matching(NSPredicate(format: "label CONTAINS %@", "M3U")).firstMatch
            // tvOS focuses the Form cell containing each SwiftUI button.
            let saved = app.cells.matching(NSPredicate(format: "label CONTAINS %@", "example.invalid")).firstMatch
            let add = app.cells["Add Connection"].firstMatch
            let edit = app.cells["Edit Connection"].firstMatch
            let save = app.cells["Save Changes"].firstMatch
            let done = app.cells["Done"].firstMatch
            let sources = app.buttons["tv.sources"].firstMatch
            remote.press(.right)
            move(to: sources)
            remote.press(.select)
            move(to: source)
            remote.press(.select)
            XCTAssertTrue(saved.wait(for: \.hasFocus, toEqual: true, timeout: 8))
            let heading = app.staticTexts["setup.title"].firstMatch
            XCTAssertTrue(heading.waitForExistence(timeout: 5))
            XCTAssertLessThan(heading.frame.maxY, saved.frame.minY)
            remote.press(.select)
            move(to: edit)
            remote.press(.select)
            move(to: save)
            XCTAssertTrue(save.isEnabled)
            XCTAssertFalse(add.exists)
            record("Editing M3U on TV")
            move(to: done)
            remote.press(.select)
            XCTAssertTrue(source.wait(for: \.hasFocus, toEqual: true, timeout: 8))
            remote.press(.select)
            move(to: add)
            remote.press(.select)
            let connect = app.buttons["Connect"].firstMatch
            XCTAssertTrue(connect.waitForExistence(timeout: 8))
            XCTAssertFalse(connect.isEnabled)
            XCTAssertFalse(save.exists)
            move(to: done)
            record("New M3U on TV")
            remote.press(.select)
            XCTAssertTrue(source.wait(for: \.hasFocus, toEqual: true, timeout: 8))
            remote.press(.menu)
            XCTAssertTrue(sources.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        }
    #endif

    #if os(tvOS)
        func testRemoteStreamRecovery() throws {
            #if targetEnvironment(simulator)
                try XCTSkipUnless(ProcessInfo.processInfo.environment["KATER_RECOVERY_START"] == "1",
                    "Use the simulator runner with the recovery fixture.")
                continueAfterFailure = false
                let app = XCUIApplication()
                app.launchArguments = ["--local-fixtures", "--muted", "--jellyfin-only",
                    "-playback.transcoding", "whenNeeded", "-language.interface", "en", "-AppleLanguages", "(de)"]
                app.launch()
                let play = app.buttons["featured.play"].firstMatch
                XCTAssertTrue(play.waitForExistence(timeout: 35))
                let remote = XCUIRemote.shared
                if !play.hasFocus { remote.press(.right) }
                XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                Thread.sleep(forTimeInterval: 5)
                remote.press(.select)
                XCTAssertTrue(app.staticTexts["Across the lake"].firstMatch.waitForExistence(timeout: 45))
                record("Server recovery")
                remote.press(.menu)
                XCTAssertTrue(play.waitForExistence(timeout: 6))
            #else
                throw XCTSkip("Use a disposable tvOS simulator.")
            #endif
        }

        func testRemoteDirectPlay() throws {
            try checkRemoteDirectPlay(german: false)
        }

        func testRemoteGermanDirectPlay() throws {
            try checkRemoteDirectPlay(german: true)
        }

        func testRemoteBitmapDirectPlay() throws {
            try checkRemoteDirectPlay(german: true, bitmap: true)
        }

        private func checkRemoteDirectPlay(german: Bool, bitmap: Bool = false) throws {
            #if targetEnvironment(simulator)
                try XCTSkipUnless(ProcessInfo.processInfo.environment["KATER_DIRECT_START"] == "1",
                    "Use the simulator runner with the Direct Play fixture.")
                continueAfterFailure = false
                let app = XCUIApplication()
                let remote = XCUIRemote.shared
                let play = app.buttons["featured.play"].firstMatch
                let cancel = app.buttons["playback.cancel"].firstMatch
                // Keep the automatic decoder, but do not let an HLS fallback
                // hide a Direct Play startup failure.
                func launch(slow: Bool) {
                    app.launchArguments = ["--local-fixtures", "--muted", "--jellyfin-only",
                        "-playback.transcoding", "directOnly", "-language.interface", german ? "de" : "en",
                        "-AppleLanguages", german ? "(en)" : "(de)"]
                    if slow { app.launchArguments.append("--slow-open") }
                    if !german && !slow { app.launchArguments.append("--stall-display-match") }
                    app.launch()
                    XCTAssertTrue(play.waitForExistence(timeout: 35))
                    if !play.hasFocus { remote.press(.right) }
                    XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                }
                func checkReturn() {
                    XCTAssertTrue(play.waitForExistence(timeout: 5))
                    XCTAssertEqual(app.state, .runningForeground)
                    XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 3))
                }

                // Cancel before the indicator appears. Keep this input independent
                // of how quickly the first HTTP request reaches the fixture.
                launch(slow: true)
                // A fresh tvOS simulator can put a Control Center hint over Home.
                // Let it clear before sending Select and Back in quick succession.
                Thread.sleep(forTimeInterval: 5)
                remote.press(.select)
                remote.press(.menu)
                checkReturn()
                // Back can also begin during the delay and end as Cancel
                // becomes visible. A focus handoff here used to lose Back.
                remote.press(.select)
                remote.press(.menu, forDuration: 0.25)
                checkReturn()

                // Leaving through the system Home button must cancel a pending
                // video just like Back. Reactivation must not start it again.
                func leaveVideo() {
                    remote.press(.home)
                    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5)
                        || app.state == .runningBackgroundSuspended)
                    app.activate()
                    checkReturn()
                    XCTAssertFalse(cancel.exists)
                }
                remote.press(.select)
                XCTAssertTrue(cancel.waitForExistence(timeout: 5))
                leaveVideo()
                app.terminate()

                launch(slow: false)
                for button in [XCUIRemote.Button.menu, .select] {
                    remote.press(.select)
                    XCTAssertTrue(cancel.waitForExistence(timeout: 5))
                    XCTAssertTrue(cancel.wait(for: \.hasFocus, toEqual: true, timeout: 3))
                    let name = german ? "Abbrechen" : "Cancel"
                    XCTAssertEqual(cancel.label, name)
                    XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", name)).count, 1)
                    remote.press(.up)
                    XCTAssertTrue(cancel.wait(for: \.hasFocus, toEqual: true, timeout: 3))
                    remote.press(button)
                    checkReturn()
                }
                remote.press(.select)
                XCTAssertTrue(cancel.waitForExistence(timeout: 5))
                let retry = app.buttons[german ? "Erneut versuchen" : "Try Again"].firstMatch
                XCTAssertTrue(retry.waitForExistence(timeout: 35))
                XCTAssertTrue(app.staticTexts[
                    german ? "Der Start der Wiedergabe dauerte zu lange. Versuche es erneut, um hier fortzusetzen."
                        : "Playback took too long to start. Try again to continue from this position."
                ].firstMatch.exists)
                let report = app.buttons[german ? "Wiedergabebericht" : "Playback Report"].firstMatch
                remote.press(.down)
                XCTAssertTrue(report.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                remote.press(.select)
                let details = app.staticTexts.matching(NSPredicate(
                    format: "label CONTAINS 'Method · Direct play' AND label CONTAINS 'Player · MPV'"
                )).firstMatch
                XCTAssertTrue(details.waitForExistence(timeout: 5))
                remote.press(.menu)
                XCTAssertTrue(retry.waitForExistence(timeout: 5))
                if report.hasFocus { remote.press(.up) }
                if !retry.hasFocus { remote.press(.right) }
                XCTAssertTrue(retry.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                remote.press(.select)
                let caption = app.staticTexts["Across the lake"].firstMatch
                if bitmap {
                    // The fixture cue spans seconds 3 to 18. Verify its
                    // rendered pixels from the screenshot in the runner.
                    Thread.sleep(forTimeInterval: 8)
                    XCTAssertFalse(caption.exists)
                } else {
                    XCTAssertTrue(caption.waitForExistence(timeout: 30))
                }
                record("Direct Play after retry")
                if german {
                    leaveVideo()
                } else {
                    remote.press(.menu)
                    XCTAssertTrue(play.waitForExistence(timeout: 6))
                }
            #else
                throw XCTSkip("Use a disposable tvOS simulator.")
            #endif
        }

        /// Use the multilingual sample as North Lake S1 E1 or as a standalone movie.
        func testRemoteTrackFocus() throws {
            #if targetEnvironment(simulator)
                continueAfterFailure = false
                let movie = ProcessInfo.processInfo.environment["KATER_TRACK_MOVIE"] == "1"
                let remote = XCUIRemote.shared
                let app = XCUIApplication()
                for native in [true, false] {
                    let german = movie ? native : !native
                    let language = german ? "de" : "en"
                    app.launchArguments = [
                        "--local-fixtures", "--muted", "--jellyfin-only",
                        "-playback.avPlayerOnly", native ? "YES" : "NO",
                        "-AppleLanguages", german ? "(en)" : "(de)", "-language.interface", language,
                    ]
                    app.launch()
                    let resume = app.buttons["featured.play"].firstMatch
                    XCTAssertTrue(resume.waitForExistence(timeout: 45))
                    if !resume.hasFocus { remote.press(.right) }
                    XCTAssertTrue(resume.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    remote.press(.select)
                    let toggle = app.buttons["playback.toggle"].firstMatch
                    let tracks = app.buttons["playback.tracks"].firstMatch
                    let captions = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'subtitle.'")).firstMatch
                    let audio = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'AAC'"))
                    let play = german ? "Abspielen" : "Play"
                    let back = app.buttons[german ? "10 Sekunden zurück" : "Back 10 seconds"].firstMatch
                    let forward = app.buttons[german ? "10 Sekunden vor" : "Forward 10 seconds"].firstMatch
                    let elapsed = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9]{2}")).firstMatch
                    XCTAssertTrue(tracks.waitForExistence(timeout: 45))
                    // Episodes and the subtitle shortcut now live inside More.
                    XCTAssertFalse(app.buttons["playback.browse"].firstMatch.exists)
                    if native {
                        XCTAssertTrue(tracks.waitForNonExistence(timeout: 12))
                        let close = app.buttons["playback.close"].firstMatch
                        XCTAssertTrue(close.waitForNonExistence(timeout: 3))
                        record("Before system Select \(language)")
                        remote.press(.select)
                        record("System Select \(language)")
                    }
                    XCTAssertTrue(toggle.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    XCTAssertEqual(toggle.label, "Pause")
                    record("Pause focus \(language)")
                    remote.press(.select)
                    let canResume = toggle.waitForExistence(timeout: 8)
                    if !canResume { record("Missing Play \(language)") }
                    XCTAssertTrue(canResume)
                    XCTAssertTrue(toggle.wait(for: \.label, toEqual: play, timeout: 8))
                    let position = native ? nil : elapsed.label
                    record("Paused \(language)")
                    func focusTracks() {
                        if !tracks.hasFocus {
                            remote.press(.up)
                            // AVKit can first focus its own track row above the timeline.
                            if movie && native && !tracks.hasFocus {
                                record("Up from movie \(language)")
                                remote.press(.up)
                            }
                            for _ in 0..<7 where !tracks.hasFocus { remote.press(.right) }
                        }
                        XCTAssertTrue(tracks.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                    }
                    var expectedAudio: String?
                    for action in ["Back", "Audio", "Subtitle", "Off", "Verify"] {
                        focusTracks()
                        remote.press(.select)
                        XCTAssertTrue(captions.waitForExistence(timeout: 8))
                        XCTAssertEqual(audio.count, 2)
                        if let expectedAudio { XCTAssertTrue(app.buttons[expectedAudio].firstMatch.isSelected) }
                        if action == "Off" { XCTAssertTrue(captions.isSelected) }
                        if action == "Verify" { XCTAssertFalse(captions.isSelected) }
                        if action == "Back" || action == "Verify" {
                            record("Track choices \(action) \(language)")
                            remote.press(.menu)
                        } else {
                            let audioIndex = audio.element(boundBy: 1).isSelected ? 0 : 1
                            if action == "Audio" { expectedAudio = audio.element(boundBy: audioIndex).label }
                            let steps = action == "Audio" ? audioIndex : (action == "Subtitle" ? 3 : 2)
                            for _ in 0..<steps { remote.press(.down) }
                            remote.press(.select)
                        }
                        XCTAssertTrue(captions.waitForNonExistence(timeout: 8))
                        XCTAssertTrue(toggle.waitForExistence(timeout: 40))
                        XCTAssertTrue(toggle.wait(for: \.label, toEqual: play, timeout: 40))
                        record("Return after \(action) \(language)")
                        XCTAssertTrue(tracks.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                        remote.press(.down)
                        let playFocused = toggle.wait(for: \.hasFocus, toEqual: true, timeout: 4)
                        record("Down after \(action) \(language)")
                        XCTAssertTrue(playFocused)
                        XCTAssertEqual(toggle.label, play)
                        if !native && action == "Back" {
                            remote.press(.left)
                            XCTAssertTrue(back.hasFocus)
                            remote.press(.right)
                            XCTAssertTrue(toggle.hasFocus)
                            remote.press(.right)
                            XCTAssertTrue(forward.hasFocus)
                            remote.press(.left)
                            XCTAssertTrue(toggle.hasFocus)
                        }
                        if let position { XCTAssertEqual(elapsed.label, position) }
                    }
                    let more = app.buttons["playback.options"].firstMatch
                    let row = app.cells.containing(.button, identifier: "playback.toggleCaptions").firstMatch
                    let shortcut = app.buttons["playback.toggleCaptions"].firstMatch
                    let disable = german ? "Untertitel deaktivieren" : "Disable Subtitles"
                    let enable = german ? "Untertitel aktivieren" : "Enable Subtitles"
                    for nextLabel in [disable, enable] {
                        focusTracks()
                        remote.press(.right)
                        XCTAssertTrue(more.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                        remote.press(.select)
                        XCTAssertTrue(row.waitForExistence(timeout: 5))
                        XCTAssertEqual(app.buttons["playback.browse"].firstMatch.exists, !movie)
                        if movie {
                            // From Playback Info, pass Finish Time, Scrub and optional Chapters.
                            for _ in 0..<4 where !row.hasFocus { remote.press(.up) }
                        } else {
                            remote.press(.down)
                        }
                        XCTAssertTrue(row.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                        XCTAssertNotEqual(shortcut.label, nextLabel)
                        remote.press(.select)
                        XCTAssertTrue(shortcut.wait(for: \.label, toEqual: nextLabel, timeout: 5))
                        XCTAssertTrue(row.hasFocus)
                        XCTAssertEqual(shortcut.label, nextLabel)
                        record("Changed shortcut \(nextLabel)")
                        remote.press(.menu)
                        XCTAssertTrue(more.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                        remote.press(.down)
                        XCTAssertTrue(toggle.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                        XCTAssertEqual(toggle.label, play)
                        XCTAssertFalse(row.exists)
                        if let position { XCTAssertEqual(elapsed.label, position) }
                        record("Down from shortcut \(nextLabel)")
                    }
                    remote.press(.select)
                    if native {
                        XCTAssertTrue(toggle.waitForNonExistence(timeout: 5))
                        record("Playing again \(language)")
                        Thread.sleep(forTimeInterval: 1.5)
                    } else {
                        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 4))
                        if let position { XCTAssertTrue(app.staticTexts[position].waitForNonExistence(timeout: 3)) }
                    }
                    record("Resumed \(language)")
                    remote.press(.menu)
                    XCTAssertTrue(resume.waitForExistence(timeout: 8))
                    app.terminate()
                }
            #else
                throw XCTSkip("Use the disposable tvOS simulator and generated sample.")
            #endif
        }

        #if targetEnvironment(simulator)
        func testRemoteHomeSettings() {
            checkRemoteSettings(german: true)
        }

        func testRemoteEnglishSettings() {
            checkRemoteSettings(german: false)
        }

        private func checkRemoteSettings(german: Bool) {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = [
                "--lineup-fixture", "-AppleLanguages", german ? "(en)" : "(de)",
                "-language.interface", german ? "de" : "en",
            ]
            app.launch()
            let remote = XCUIRemote.shared
            let home = app.buttons["tv.homeSettings"].firstMatch
            openSettingsFromEmptyHome(app)
            XCTAssertTrue(home.waitForExistence(timeout: 8))
            XCTAssertEqual(home.label, german ? "Startseite und Suche" : "Home & Search")
            record("TV settings tab")
            remote.press(.right)
            for _ in 0..<3 where !home.hasFocus { remote.press(.down) }
            XCTAssertTrue(home.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            record("TV preferences")

            func visit(_ row: XCUIElement, _ destination: XCUIElement, reading: [String] = []) {
                XCTAssertTrue(row.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                let title = row.label
                remote.press(.select)
                XCTAssertTrue(destination.waitForExistence(timeout: 8), title)
                record("TV – " + title)
                if !reading.isEmpty {
                    let stops = [destination] + reading.map { app.descendants(matching: .any)[$0].firstMatch }
                    // A Form can focus the enclosing cell instead of the Toggle or Picker.
                    func focused(_ control: XCUIElement) -> Bool {
                        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true"))
                        let row = rows.firstMatch
                        guard row.waitForExistence(timeout: 4), control.exists else { return false }
                        return row.frame.contains(CGPoint(x: control.frame.midX, y: control.frame.midY))
                            && abs(row.frame.midY - control.frame.midY) < control.frame.height / 2
                    }
                    XCTAssertTrue(focused(destination), title)
                    for stop in stops.dropFirst() {
                        remote.press(.down)
                        XCTAssertTrue(focused(stop), title)
                    }
                    record("Reading – " + title)
                    for stop in stops.dropLast().reversed() {
                        remote.press(.up)
                        XCTAssertTrue(focused(stop), title)
                    }
                }
                remote.press(.menu)
                XCTAssertTrue(row.wait(for: \.hasFocus, toEqual: true, timeout: 5), title)
            }

            let controls = app.descendants(matching: .any)
            remote.press(.up)
            visit(app.buttons[german ? "Wiedergabe" : "Playback"].firstMatch, controls["settings.autoplay"].firstMatch,
                  reading: ["playback.introMode"])
            remote.press(.down)
            visit(home, controls["settings.topShelf"].firstMatch)
            remote.press(.down)
            visit(app.buttons[german ? "Sprache" : "Language"].firstMatch, controls["language.interface"].firstMatch,
                  reading: ["language.metadata", "language.originals"])
            let sources = app.buttons["tv.sources"].firstMatch
            remote.press(.down)
            XCTAssertTrue(sources.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            remote.press(.select)
            XCTAssertTrue(app.descendants(matching: .any)["listening.source"].firstMatch.waitForExistence(timeout: 8))
            record("TV sources")
            remote.press(.menu)
            XCTAssertTrue(sources.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            let services = app.buttons[german ? "Dienste und Datenschutz" : "Services & Privacy"].firstMatch
            for _ in 0..<3 where !services.hasFocus { remote.press(.down) }
            visit(services, controls["privacy.open"].firstMatch)
            remote.press(.down)
            let report = app.buttons[german ? "Wiedergabebericht" : "Playback Report"].firstMatch
            visit(report, app.buttons[german ? "Fertig" : "Done"].firstMatch)
            for _ in 0..<6 where !home.hasFocus { remote.press(.up) }
            XCTAssertTrue(home.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        }

        func testRemotePlaybackReport() throws {
            #if targetEnvironment(simulator)
                continueAfterFailure = false
                let remote = XCUIRemote.shared
                for german in [true, false] {
                    let app = XCUIApplication()
                    app.launchArguments = ["--lineup-fixture", "-AppleLanguages", german ? "(en)" : "(de)",
                        "-language.interface", german ? "de" : "en"]
                    app.launch()
                    openSettingsFromEmptyHome(app)
                    let label = german ? "Wiedergabebericht" : "Playback Report"
                    let report = app.buttons[label].firstMatch
                    XCTAssertTrue(report.waitForExistence(timeout: 8))
                    remote.press(.right)
                    for _ in 0..<7 where !report.hasFocus { remote.press(.down) }
                    XCTAssertTrue(report.hasFocus)
                    remote.press(.select)

                    let title = app.staticTexts["report.title"].firstMatch
                    let privacy = app.staticTexts["report.privacy"].firstMatch
                    let details = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Playback · Idle'")).firstMatch
                    let done = app.buttons[german ? "Fertig" : "Done"].firstMatch
                    XCTAssertTrue(title.waitForExistence(timeout: 5))
                    XCTAssertTrue(details.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    XCTAssertEqual(title.label, label)
                    XCTAssertLessThan(title.frame.maxY, privacy.frame.minY)
                    XCTAssertLessThan(privacy.frame.maxY, details.frame.minY)
                    XCTAssertLessThan(details.frame.maxY, done.frame.minY)
                    XCTAssertTrue(app.frame.contains(done.frame))
                    record(label)
                    remote.press(.down)
                    XCTAssertTrue(done.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    if german {
                        remote.press(.up)
                        XCTAssertTrue(details.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                        remote.press(.menu)
                    } else {
                        remote.press(.select)
                    }
                    XCTAssertTrue(report.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    app.terminate()
                }
            #else
                throw XCTSkip("Use a disposable tvOS simulator.")
            #endif
        }

        func testRemoteGuideBoundary() throws {
            continueAfterFailure = false
            for language in ["en", "de"] {
                let app = XCUIApplication()
                app.launchArguments = ["--lineup-fixture", "--guide-boundary", "--live-tab",
                                       "-AppleLanguages", language == "de" ? "(en)" : "(de)", "-language.interface", language]
                app.launch()
                let remote = XCUIRemote.shared
                let first = app.buttons["channel.Field 1 HD"].firstMatch
                let guide = app.buttons["guide.open"].firstMatch
                XCTAssertTrue(first.waitForExistence(timeout: 45))
                for _ in 0..<4 where !first.hasFocus {
                    remote.press(.right)
                    if app.buttons["live.search"].firstMatch.hasFocus { remote.press(.down) }
                }
                XCTAssertTrue(first.hasFocus)
                XCTAssertTrue(first.label.contains("Match Day"), first.label)
                record(language + " before boundary")
                for _ in 0..<4 where !guide.hasFocus {
                    if first.hasFocus { remote.press(.up) } else { remote.press(.right) }
                }
                XCTAssertTrue(guide.hasFocus)
                remote.press(.select)
                let station = app.buttons["station.Field 1 HD"].firstMatch
                XCTAssertTrue(station.wait(for: \.hasFocus, toEqual: true, timeout: 8))
                func footer(_ text: String) -> XCUIElement {
                    app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
                }
                XCTAssertTrue(footer("Field 1 HD · Match Day").waitForExistence(timeout: 5))
                remote.press(.right)
                XCTAssertTrue(station.hasFocus)
                XCTAssertTrue(station.label.contains("Road Race"), station.label)
                XCTAssertTrue(footer("Field 1 HD · Match Day").exists)
                record(language + " looking ahead")
                remote.press(.left)
                remote.press(.down)
                XCTAssertTrue(app.buttons["station.Field 2 HD"].firstMatch.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                let missing = language == "de" ? "Keine Programmdaten" : "No listings"
                XCTAssertTrue(footer("Field 2 HD · " + missing).waitForExistence(timeout: 5))
                record(language + " missing listing")
                remote.press(.up)
                XCTAssertTrue(station.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                XCTAssertTrue(footer("Field 1 HD · Extra Time").waitForExistence(timeout: 45))
                record(language + " guide after boundary")
                remote.press(.menu)
                XCTAssertTrue(first.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                record(language + " back after boundary")
                let label = first.label
                let current = try XCTUnwrap(label.range(of: "Extra Time"))
                let next = try XCTUnwrap(label.range(of: "Trackside"))
                XCTAssertLessThan(current.lowerBound, next.lowerBound)
                XCTAssertFalse(first.label.contains("Match Day"))
                app.terminate()
            }
        }

        func testRemoteGermanLineup() throws {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = ["--lineup-fixture", "--live-tab", "-AppleLanguages", "(en)", "-language.interface", "de"]
            app.launch()
            let remote = XCUIRemote.shared
            let first = app.buttons["channel.Field 1 HD"].firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 90))
            for _ in 0..<4 where !first.hasFocus {
                remote.press(.right)
                if app.buttons["live.search"].firstMatch.hasFocus { remote.press(.down) }
            }
            XCTAssertTrue(first.hasFocus)
            XCTAssertTrue(app.staticTexts["Danach"].firstMatch.exists)
            record("TV German lineup")
            remote.press(.left)
            XCTAssertFalse(first.hasFocus)
            Thread.sleep(forTimeInterval: 0.5)
            record("TV German groups")
            remote.press(.right)
            XCTAssertTrue(first.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        }
        #endif

        func testRemoteLibrary() throws {
            try exerciseRemoteLibrary(german: false)
        }

        func testRemoteGermanLibrary() throws {
            try exerciseRemoteLibrary(german: true)
        }

        private func exerciseRemoteLibrary(german: Bool) throws {
            #if !targetEnvironment(simulator)
                throw XCTSkip("Use the local Jellyfin fixture in Simulator.")
            #endif
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = [
                "--local-fixtures", "--muted", "--jellyfin-only",
                "-AppleLanguages", german ? "(en)" : "(de)", "-language.interface", german ? "de" : "en",
            ]
            app.launch()
            let remote = XCUIRemote.shared
            let play = app.buttons["featured.play"].firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 45))
            XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            record("TV Home")
            let initialY = play.frame.midY
            let firstTile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'film.'")).firstMatch
            remote.press(.down)
            XCTAssertTrue(firstTile.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            record("TV first shelf")
            XCTAssertLessThan(firstTile.frame.midY, initialY)
            remote.press(.up)
            XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            XCTAssertEqual(play.frame.midY, initialY, accuracy: 10)
            record("TV return to hero")
            remote.press(.right)
            let details = app.buttons["featured.details"].firstMatch
            XCTAssertTrue(details.wait(for: \.hasFocus, toEqual: true, timeout: 4))
            remote.press(.select)
            XCTAssertTrue(app.buttons["title.play"].waitForExistence(timeout: 8))
            let season = app.buttons["season.picker"].firstMatch
            record("TV series")
            remote.press(.down)
            // A glass Menu on tvOS 27 can route focus to its inner control.
            XCTAssertTrue(
                season.wait(for: \.hasFocus, toEqual: true, timeout: 1)
                    || season.otherElements.firstMatch.wait(for: \.hasFocus, toEqual: true, timeout: 3))
            XCTAssertEqual(season.label, german ? "Staffel 1" : "Season 1")
            remote.press(.down)
            let first = app.buttons["episode.S1 E1"].firstMatch
            XCTAssertTrue(first.wait(for: \.hasFocus, toEqual: true, timeout: 4))
            remote.press(.right)
            XCTAssertTrue(app.buttons["episode.S1 E2"].wait(for: \.hasFocus, toEqual: true, timeout: 4))
            record("TV season")
            remote.press(.menu)
            XCTAssertTrue(details.wait(for: \.hasFocus, toEqual: true, timeout: 6))
            remote.press(.menu)
            let library = app.descendants(matching: .any)[german ? "Mediathek" : "Library"].firstMatch
            XCTAssertTrue(library.waitForExistence(timeout: 6))
            record("TV sidebar")
            remote.press(.right)
            XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        }

        #if targetEnvironment(simulator)
        func testRemoteMore() throws {
            continueAfterFailure = false
            let remote = XCUIRemote.shared
            let app = XCUIApplication()
            for live in [false, true] {
                let language = live ? "en" : "de"
                app.launchArguments = ["--local-fixtures", "--muted", live ? "--live-tab" : "--jellyfin-only",
                    "-AppleLanguages", live ? "(de)" : "(en)", "-language.interface", language]
                app.launch()
                let start = app.buttons[live ? "channel.Field One" : "featured.play"].firstMatch
                XCTAssertTrue(start.waitForExistence(timeout: 45))
                for _ in 0..<4 where !start.hasFocus {
                    remote.press(.right)
                    if live && app.buttons["live.search"].firstMatch.hasFocus { remote.press(.down) }
                }
                XCTAssertTrue(start.hasFocus)
                remote.press(.select)
                let options = app.buttons["playback.options"].firstMatch
                let child = options.otherElements.firstMatch
                var focused: Bool { options.hasFocus || (child.exists && child.hasFocus) }
                XCTAssertTrue(options.waitForExistence(timeout: 45))
                let close = app.buttons["playback.close"].firstMatch
                let toggle = app.buttons["playback.toggle"].firstMatch
                XCTAssertTrue((live ? close : toggle).wait(for: \.hasFocus, toEqual: true, timeout: 5))
                remote.press(.playPause)
                XCTAssertTrue(toggle.wait(for: \.label, toEqual: live ? "Play" : "Abspielen", timeout: 4))
                let browse = app.buttons["playback.browse"].firstMatch
                if !focused && !(browse.exists && browse.hasFocus) && !close.hasFocus {
                    remote.press(.up)
                }
                for _ in 0..<4 where !focused { remote.press(.right) }
                record("More focus \(language)")
                XCTAssertTrue(focused)
                XCTAssertEqual(options.label, live ? "More" : "Mehr")
                let pausedTime = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9]{2}")).firstMatch
                let position = live ? nil : pausedTime.label
                let info = app.descendants(matching: .any)[live ? "Playback Info" : "Wiedergabeinfo"].firstMatch
                remote.press(.select)
                XCTAssertTrue(info.waitForExistence(timeout: 5))
                record("More menu \(language)")
                remote.press(.down)
                remote.press(.up)
                remote.press(.menu)
                XCTAssertTrue(info.waitForNonExistence(timeout: 5))
                record("More return \(language)")
                XCTAssertTrue(focused)
                XCTAssertEqual(options.label, live ? "More" : "Mehr")
                XCTAssertEqual(toggle.label, live ? "Play" : "Abspielen")
                if let position { XCTAssertEqual(pausedTime.label, position) }
                try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .textClipped])
                remote.press(.menu)
                app.terminate()
            }
        }
        #endif

        #if targetEnvironment(simulator)
        private func revealEpisode(
            in app: XCUIApplication, german: Bool, duringFade: Bool = false
        ) -> (XCUIElement, XCUIElement) {
            let remote = XCUIRemote.shared
            app.launchArguments = [
                "--local-fixtures", "--muted", "--jellyfin-only",
                "-AppleLanguages", german ? "(en)" : "(de)", "-language.interface", german ? "de" : "en",
            ]
            app.launch()
            let play = app.buttons["featured.play"].firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 45))
            if !play.hasFocus { remote.press(.right) }
            XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            remote.press(.select)
            let toggle = app.buttons["playback.toggle"].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 45))
            if duringFade {
                // XCTest's normal one-second polling can miss the 180ms transition.
                Thread.sleep(forTimeInterval: 2)
                let deadline = ContinuousClock.now.advanced(by: .seconds(8))
                while toggle.exists && ContinuousClock.now < deadline {
                    Thread.sleep(forTimeInterval: 0.015)
                }
                XCTAssertFalse(toggle.exists)
            } else {
                XCTAssertTrue(toggle.waitForNonExistence(timeout: 10))
            }
            remote.press(.select)
            XCTAssertTrue(toggle.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            return (play, toggle)
        }

        /// Select on a hidden transport must reveal Pause without stopping the episode.
        func testRemoteReveal() {
            continueAfterFailure = false
            let remote = XCUIRemote.shared
            let app = XCUIApplication()
            // Run both launches on the same simulator, preserving the first session's progress.
            for german in [true, false] {
                let language = german ? "de" : "en"
                let (play, toggle) = revealEpisode(in: app, german: german, duringFade: true)

                // A button label alone cannot distinguish a pause from a stale label.
                let action = toggle.label
                // The generated episode is 25 minutes long. Remaining time has a minus sign.
                let elapsed = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9]{2}"))
                let initial = elapsed.firstMatch.label
                record("Revealed controls – \(language) – \(initial)")
                let changed = elapsed.matching(NSPredicate(format: "label != %@", initial)).firstMatch
                XCTAssertTrue(changed.waitForExistence(timeout: 2.5), "\(language) · \(action) · time stuck at \(initial)")
                let current = elapsed.firstMatch.label
                XCTAssertEqual(initial.compare(current, options: .numeric), .orderedAscending, "\(initial) → \(current)")
                XCTAssertEqual(action, "Pause", "\(language) · time advanced from \(initial) to \(current)")
                XCTAssertTrue(toggle.hasFocus)
                remote.press(.select)
                XCTAssertTrue(toggle.wait(for: \.label, toEqual: german ? "Abspielen" : "Play", timeout: 3))
                let paused = elapsed.firstMatch.label
                record("Paused the episode – \(language) – \(paused)")
                XCTAssertFalse(app.staticTexts[paused].waitForNonExistence(timeout: 1.5))
                remote.press(.menu)
                XCTAssertTrue(play.waitForExistence(timeout: 10))
                app.terminate()
            }
        }

        func testRemoteSubtitleShortcut() {
            continueAfterFailure = false
            let remote = XCUIRemote.shared
            let app = XCUIApplication()
            for german in [true, false] {
                let language = german ? "de" : "en"
                let (_, toggle) = revealEpisode(in: app, german: german)
                remote.press(.select)
                XCTAssertTrue(toggle.wait(for: \.label, toEqual: german ? "Abspielen" : "Play", timeout: 5))
                let time = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9]{2}")).firstMatch
                let paused = time.label
                let options = app.buttons["playback.options"].firstMatch
                let browse = app.cells.containing(.button, identifier: "playback.browse").firstMatch
                let captions = app.buttons["playback.toggleCaptions"].firstMatch
                let row = app.cells.containing(.button, identifier: "playback.toggleCaptions").firstMatch
                let enable = german ? "Untertitel aktivieren" : "Enable Subtitles"
                let disable = german ? "Untertitel deaktivieren" : "Disable Subtitles"
                var previous: String?
                for step in ["Change", "Restore"] {
                    remote.press(.up)
                    if !options.hasFocus { remote.press(.right) }
                    XCTAssertTrue(options.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    remote.press(.select)
                    XCTAssertTrue(browse.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    remote.press(.down)
                    XCTAssertTrue(row.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    let current = captions.label
                    XCTAssertTrue([enable, disable].contains(current), current)
                    if let previous { XCTAssertEqual(current, previous) }
                    record("Subtitle shortcut – \(language) – \(step)")
                    remote.press(.select)
                    let next = current == enable ? disable : enable
                    XCTAssertTrue(captions.wait(for: \.label, toEqual: next, timeout: 5))
                    previous = next
                    record("Changed subtitles – \(language) – \(step)")
                    remote.press(.menu)
                    XCTAssertTrue(options.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    remote.press(.down)
                    XCTAssertTrue(toggle.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                    XCTAssertEqual(toggle.label, german ? "Abspielen" : "Play")
                    XCTAssertEqual(time.label, paused)
                    record("Down from More – \(language) – \(step)")
                }
                remote.press(.select)
                XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 4))
                XCTAssertTrue(app.staticTexts[paused].waitForNonExistence(timeout: 2.5))
                XCTAssertEqual(paused.compare(time.label, options: .numeric), .orderedAscending)
                app.terminate()
            }
        }

        func testRemoteTrackReturn() {
            continueAfterFailure = false
            let remote = XCUIRemote.shared
            let app = XCUIApplication()
            for german in [true, false] {
                let language = german ? "de" : "en"
                let (_, toggle) = revealEpisode(in: app, german: german)
                let tracks = app.buttons["playback.tracks"].firstMatch
                let time = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9]{2}")).firstMatch
                let subtitle = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'subtitle.'")).firstMatch
                let off = app.buttons[german ? "Aus" : "Off"].firstMatch
                let audio = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'AAC'"))
                let play = german ? "Abspielen" : "Play"
                func focusTracks() {
                    if !tracks.hasFocus {
                        remote.press(.up)
                        if app.buttons["playback.options"].firstMatch.hasFocus { remote.press(.left) }
                        if app.buttons["playback.close"].firstMatch.hasFocus { remote.press(.right) }
                    }
                    XCTAssertTrue(tracks.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                }
                var previousAudio: String?
                var previousSubtitle: Bool?
                for step in ["Back", "Audio", "Change subtitles", "Restore subtitles", "Back again"] {
                    XCTAssertEqual(toggle.label, "Pause")
                    remote.press(.select)
                    XCTAssertTrue(toggle.wait(for: \.label, toEqual: play, timeout: 5))
                    let paused = time.label
                    record("Paused before \(step) – \(language)")
                    focusTracks()
                    remote.press(.select)
                    XCTAssertTrue(subtitle.waitForExistence(timeout: 8))
                    record("Choose \(step) – \(language)")
                    XCTAssertEqual(audio.count, 2)
                    if let previousAudio { XCTAssertTrue(app.buttons[previousAudio].firstMatch.isSelected) }
                    if let previousSubtitle {
                        XCTAssertEqual(subtitle.isSelected, previousSubtitle)
                        XCTAssertEqual(off.isSelected, !previousSubtitle)
                    }
                    if step.hasPrefix("Back") {
                        remote.press(.menu)
                    } else {
                        let number: Int
                        if step == "Audio" {
                            number = audio.element(boundBy: 1).isSelected ? 0 : 1
                            previousAudio = audio.element(boundBy: number).label
                        } else {
                            // Resuming can restore the provider's last selection in either language.
                            let enable = !subtitle.isSelected
                            XCTAssertEqual(off.isSelected, enable)
                            number = enable ? 3 : 2
                            previousSubtitle = enable
                        }
                        for _ in 0..<number { remote.press(.down) }
                        remote.press(.select)
                    }
                    XCTAssertTrue(subtitle.waitForNonExistence(timeout: 6))
                    XCTAssertTrue(toggle.wait(for: \.label, toEqual: play, timeout: 40))
                    record("After \(step) – \(language)")
                    // A change that reloads the AVPlayer item may put focus directly on Play.
                    if toggle.hasFocus && step == "Audio" { focusTracks() }
                    XCTAssertTrue(tracks.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                    if step == "Back" {
                        XCTAssertFalse(toggle.waitForNonExistence(timeout: 5))
                    }
                    remote.press(.down)
                    XCTAssertTrue(toggle.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                    record("Down after \(step) – \(language)")
                    if step == "Back again" {
                        let back = app.buttons[german ? "10 Sekunden zurück" : "Back 10 seconds"].firstMatch
                        let forward = app.buttons[german ? "10 Sekunden vor" : "Forward 10 seconds"].firstMatch
                        remote.press(.left)
                        XCTAssertTrue(back.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                        remote.press(.right)
                        XCTAssertTrue(toggle.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                        remote.press(.right)
                        XCTAssertTrue(forward.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                        remote.press(.left)
                        XCTAssertTrue(toggle.wait(for: \.hasFocus, toEqual: true, timeout: 4))
                        record("Returned from both seek buttons – \(language)")
                    }
                    XCTAssertEqual(toggle.label, play)
                    XCTAssertEqual(time.label, paused)
                    remote.press(.select)
                    XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 4))
                    XCTAssertTrue(app.staticTexts[paused].waitForNonExistence(timeout: 2.5))
                    XCTAssertEqual(paused.compare(time.label, options: .numeric), .orderedAscending)
                    record("Playing after \(step) – \(language)")
                }
                app.terminate()
            }
        }

        func testRemoteSleepTimer() {
            continueAfterFailure = false
            let remote = XCUIRemote.shared
            let app = XCUIApplication()
            for german in [true, false] {
                let language = german ? "de" : "en"
                let (_, toggle) = revealEpisode(in: app, german: german)
                remote.press(.up)
                let options = app.buttons["playback.options"].firstMatch
                if !options.hasFocus { remote.press(.right) }
                XCTAssertTrue(options.hasFocus)
                record("More – \(language)")
                remote.press(.select)
                let browse = app.cells.containing(.button, identifier: "playback.browse").firstMatch
                XCTAssertTrue(browse.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                record("Episodes – \(language)")
                let timer = app.buttons["playback.sleep"].firstMatch
                let row = app.cells.containing(.button, identifier: "playback.sleep").firstMatch
                var timerFocused: Bool {
                    if row.exists && row.hasFocus { return true }
                    guard timer.exists else { return false }
                    let inner = timer.otherElements.firstMatch
                    return timer.hasFocus || (inner.exists && inner.hasFocus)
                }
                for _ in 0..<10 {
                    if timerFocused { break }
                    remote.press(.down)
                }
                record("Sleep Timer – \(language)")
                XCTAssertTrue(timerFocused)
                XCTAssertEqual(timer.label, german ? "Einschlaftimer" : "Sleep Timer")
                remote.press(.down)
                XCTAssertFalse(timerFocused)
                remote.press(.up)
                XCTAssertTrue(timerFocused)
                remote.press(.select)
                let end = app.descendants(matching: .any)[german ? "Ende der Folge" : "End of Episode"].firstMatch
                XCTAssertTrue(end.waitForExistence(timeout: 5))
                record("Choices – \(language)")
                remote.press(.menu)
                XCTAssertTrue(end.waitForNonExistence(timeout: 5))
                record("Cancelled – \(language)")
                XCTAssertTrue(timerFocused)
                remote.press(.menu)
                XCTAssertTrue(options.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                XCTAssertEqual(toggle.label, "Pause")
                record("Back to More – \(language)")
                app.terminate()
            }
        }
        #endif

        func testRemoteEpisodes() throws {
            let app = try launch()
            let remote = XCUIRemote.shared
            let play = app.buttons["featured.play"].firstMatch
            XCTAssertTrue(play.waitForExistence(timeout: 45))
            if !play.hasFocus { remote.press(.right) }
            XCTAssertTrue(play.hasFocus)
            remote.press(.select)
            let toggle = app.buttons["playback.toggle"].firstMatch
            let options = app.buttons["playback.options"].firstMatch
            XCTAssertTrue(toggle.waitForExistence(timeout: 45))
            XCTAssertTrue(toggle.waitForNonExistence(timeout: 10))
            remote.press(.select)
            XCTAssertTrue(toggle.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            XCTAssertFalse(app.staticTexts["playback.endTime"].exists)
            XCTAssertTrue(app.buttons["playback.tracks"].exists)
            XCTAssertFalse(app.buttons["playback.browse"].exists)
            record("TV episode controls")
            remote.press(.up)
            if !options.hasFocus { remote.press(.right) }
            XCTAssertTrue(options.hasFocus)
            remote.press(.select)
            let browse = app.cells.containing(.button, identifier: "playback.browse").firstMatch
            XCTAssertTrue(browse.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            // The four-second fade must never dismiss an active menu.
            XCTAssertFalse(browse.waitForNonExistence(timeout: 5))
            XCTAssertTrue(browse.hasFocus)
            remote.press(.down)
            XCTAssertTrue(browse.wait(for: \.hasFocus, toEqual: false, timeout: 5))
            remote.press(.up)
            XCTAssertTrue(browse.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            remote.press(.select)
            let playing = app.buttons["switch.S1 E1"].firstMatch
            XCTAssertTrue(playing.waitForExistence(timeout: 10))
            remote.press(.menu)
            XCTAssertTrue(options.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            XCTAssertTrue(playing.waitForNonExistence(timeout: 5))
            remote.press(.select)
            XCTAssertTrue(browse.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            remote.press(.select)
            let next = app.buttons["switch.S1 E2"]
            XCTAssertTrue(next.waitForExistence(timeout: 10))
            let current = app.buttons["switch.S1 E1"].firstMatch
            XCTAssertTrue(current.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            XCTAssertGreaterThan(next.frame.minX, app.frame.midX)
            for _ in 0..<4 where !next.hasFocus { remote.press(.down) }
            record("TV episode picker")
            XCTAssertTrue(next.hasFocus)
            remote.press(.select)
            XCTAssertTrue(next.waitForNonExistence(timeout: 10))
            XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 35))
            remote.press(.menu)
            XCTAssertTrue(play.waitForExistence(timeout: 10))
        }

        #if targetEnvironment(simulator)
        func testRemoteGuideGroups() {
            continueAfterFailure = false
            let app = XCUIApplication()
            let remote = XCUIRemote.shared
            let guide = app.buttons["guide.open"].firstMatch
            let search = app.buttons["live.search"].firstMatch

            var missingFocus: [String] = []
            var language = ""

            func openGuide(_ name: String) -> Bool {
                let channel = app.buttons["channel." + name].firstMatch
                XCTAssertTrue(channel.waitForExistence(timeout: 45), name)
                for _ in 0..<4 where !guide.hasFocus {
                    if channel.hasFocus { remote.press(.up) }
                    else { remote.press(.right) }
                    if search.hasFocus { remote.press(.right) }
                }
                XCTAssertTrue(guide.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                record(language + " channels – " + name)
                remote.press(.select)
                let station = app.buttons["station." + name].firstMatch
                XCTAssertTrue(station.waitForExistence(timeout: 10), name)
                let focused = station.wait(for: \.hasFocus, toEqual: true, timeout: 5)
                record(language + " guide – " + name)
                if !focused { missingFocus.append(language + " guide – " + name) }
                remote.press(.menu)
                let returned = channel.wait(for: \.hasFocus, toEqual: true, timeout: 5)
                guard app.state == .runningForeground else {
                    missingFocus.append(language + " Back exited Kater – " + name)
                    return false
                }
                record(language + " guide return – " + name)
                if !returned { missingFocus.append(language + " guide return – " + name) }
                return returned
            }

            func choose(_ group: String, down: Bool) {
                remote.press(.menu)
                let row = app.buttons[group].firstMatch
                for _ in 0..<8 {
                    if row.exists && row.hasFocus { break }
                    remote.press(down ? .down : .up)
                }
                record(language + " choose " + group)
                XCTAssertTrue(row.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                remote.press(.select)
            }

            func launch(german: Bool) {
                app.launchArguments = [
                    "--lineup-fixture", "--live-tab", "-AppleLanguages", german ? "(en)" : "(de)",
                    "-language.interface", german ? "de" : "en",
                ]
                app.launch()
                let first = app.buttons["channel.Field 1 HD"].firstMatch
                XCTAssertTrue(first.waitForExistence(timeout: 90))
                for _ in 0..<4 where !first.hasFocus {
                    remote.press(.right)
                    if search.hasFocus { remote.press(.down) }
                }
                XCTAssertTrue(first.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            }

            for german in [false, true] {
                language = german ? "German" : "English"
                let news = "live.group.DE| News"
                let league = "live.group.DE| League HD/4K"
                // Each direction starts with a clean selection. If Back exits
                // the app, never send a remote command to the Home Screen.
                for fromNews in [false, true] {
                    launch(german: german)
                    if fromNews { choose(news, down: true) }
                    if openGuide(fromNews ? "Stage 1 HD" : "Field 1 HD") {
                        choose(fromNews ? league : news, down: !fromNews)
                        _ = openGuide(fromNews ? "Field 1 HD" : "Stage 1 HD")
                    }
                    app.terminate()
                }
                launch(german: german)
                choose("live.shortcut.favourites", down: false)
                let empty = app.staticTexts[german ? "Noch keine Favoriten" : "No favourites yet"].firstMatch
                XCTAssertTrue(empty.waitForExistence(timeout: 8))
                record(language + " empty favourites")
                for _ in 0..<4 where !guide.hasFocus { remote.press(.right) }
                XCTAssertTrue(guide.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                remote.press(.select)
                let noChannels = app.staticTexts[german ? "Keine Sender" : "No channels"].firstMatch
                XCTAssertTrue(noChannels.waitForExistence(timeout: 8))
                XCTAssertFalse(app.buttons["playback.close"].exists)
                let find = app.buttons["guide.search"].firstMatch
                let canSearch = find.wait(for: \.hasFocus, toEqual: true, timeout: 5)
                record(language + " empty guide")
                if canSearch {
                    XCTAssertTrue(find.isHittable)
                    remote.press(.select)
                    let field = app.textFields["guide.query"].firstMatch
                    XCTAssertTrue(field.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    record(language + " search empty guide")
                    remote.press(.up)
                    XCTAssertTrue(find.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    remote.press(.select)
                    XCTAssertTrue(field.waitForNonExistence(timeout: 5))
                    XCTAssertTrue(find.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                } else {
                    missingFocus.append(language + " empty guide")
                }
                remote.press(.menu)
                if !empty.waitForExistence(timeout: 5) || !guide.wait(for: \.hasFocus, toEqual: true, timeout: 5) {
                    missingFocus.append(language + " empty guide return")
                }
                if app.state == .runningForeground { record(language + " empty guide return") }
                app.terminate()
            }
            XCTAssertEqual(missingFocus, [])
        }
        #endif

        #if targetEnvironment(simulator)
        private func openEpisodes(in app: XCUIApplication) {
            let remote = XCUIRemote.shared
            let browse = app.buttons["playback.browse"].firstMatch
            let tracks = app.buttons["playback.tracks"].firstMatch
            XCTAssertTrue(tracks.waitForExistence(timeout: 45))
            if browse.exists {
                // AVKit can focus its own timeline before reaching the top row.
                for _ in 0..<3 {
                    if browse.hasFocus || app.buttons["playback.close"].hasFocus || tracks.hasFocus { break }
                    remote.press(.up)
                }
                if app.buttons["playback.close"].hasFocus { remote.press(.right) }
                for _ in 0..<4 where !browse.hasFocus { remote.press(.left) }
                record("Opening Episodes")
                XCTAssertTrue(browse.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            } else {
                // The simplified transport puts Episodes inside More.
                let options = app.buttons["playback.options"].firstMatch
                remote.press(.up)
                if !options.hasFocus { remote.press(.right) }
                XCTAssertTrue(options.hasFocus)
                remote.press(.select)
                let row = app.cells.containing(.button, identifier: "playback.browse").firstMatch
                XCTAssertTrue(row.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            }
            remote.press(.select)
        }

        func testRemoteSeason() {
            continueAfterFailure = false
            let app = XCUIApplication()
            let remote = XCUIRemote.shared
            for german in [true, false] {
                let language = german ? "de" : "en"
                app.launchArguments = [
                    "--local-fixtures", "--muted", "--jellyfin-only",
                    "-AppleLanguages", german ? "(en)" : "(de)", "-language.interface", language,
                ]
                app.launch()
                let play = app.buttons["featured.play"].firstMatch
                XCTAssertTrue(play.waitForExistence(timeout: 45))
                if !play.hasFocus { remote.press(.right) }
                XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                remote.press(.select)
                openEpisodes(in: app)
                let current = app.buttons["switch.S1 E1"].firstMatch
                let other = app.buttons["switch.S2 E1"].firstMatch
                let season = app.buttons["switch.season"].firstMatch
                let next = app.buttons["switch.S1 E2"].firstMatch
                let watched = german ? "Gesehen" : "Watched"
                XCTAssertTrue(current.wait(for: \.hasFocus, toEqual: true, timeout: 6))
                XCTAssertTrue(current.isSelected)
                XCTAssertFalse(next.isSelected)
                XCTAssertEqual(next.value as? String, watched)
                record("Playing – \(language)")
                remote.press(.up)
                XCTAssertTrue(season.waitForExistence(timeout: 5))
                let firstLabel = german ? "Staffel 1" : "Season 1"
                let secondLabel = german ? "Staffel 2" : "Season 2"
                let secondChoice = app.descendants(matching: .any)[secondLabel].firstMatch
                XCTAssertEqual(season.label, firstLabel)
                record("First season – \(language)")
                remote.press(.select)
                XCTAssertTrue(secondChoice.waitForExistence(timeout: 5))
                record("Season choices – \(language)")
                remote.press(.down)
                remote.press(.menu)
                XCTAssertTrue(secondChoice.waitForNonExistence(timeout: 5))
                XCTAssertTrue(current.waitForExistence(timeout: 5))
                XCTAssertTrue(current.isSelected)
                XCTAssertEqual(season.label, firstLabel)
                record("Season unchanged – \(language)")
                remote.press(.select)
                XCTAssertTrue(secondChoice.waitForExistence(timeout: 5))
                if !secondChoice.hasFocus { remote.press(.down) }
                remote.press(.select)
                XCTAssertTrue(other.waitForExistence(timeout: 6))
                if !other.hasFocus { remote.press(.down) }
                XCTAssertTrue(other.wait(for: \.hasFocus, toEqual: true, timeout: 6))
                record("Second season – \(language)")
                XCTAssertFalse(other.isSelected)
                XCTAssertEqual(other.value as? String, watched)
                XCTAssertEqual(season.label, secondLabel)
                remote.press(.up)
                remote.press(.select)
                let firstChoice = app.descendants(matching: .any)[firstLabel].firstMatch
                XCTAssertTrue(firstChoice.waitForExistence(timeout: 5))
                if !firstChoice.hasFocus { remote.press(.up) }
                remote.press(.select)
                XCTAssertTrue(current.waitForExistence(timeout: 6))
                if !current.hasFocus { remote.press(.down) }
                XCTAssertTrue(current.wait(for: \.hasFocus, toEqual: true, timeout: 6))
                XCTAssertTrue(current.isSelected)
                XCTAssertFalse(next.isSelected)
                XCTAssertEqual(season.label, firstLabel)
                record("Back to playing – \(language)")
                remote.press(.menu)
                XCTAssertTrue(current.waitForNonExistence(timeout: 5))
                app.terminate()
            }
        }
        #endif

        /// A failed switch can be abandoned or retried without losing the playing episode.
        func testRemoteEpisodeRecovery() throws {
            #if !targetEnvironment(simulator)
                throw XCTSkip("Use the disposable Jellyfin fixture in Simulator.")
            #else
                continueAfterFailure = false
                let app = XCUIApplication()
                app.launchArguments = [
                    "--local-fixtures", "--muted", "--jellyfin-only", "--fail-episode-switch",
                    "-AppleLanguages", "(de)", "-language.interface", "en",
                ]
                app.launch()
                let remote = XCUIRemote.shared
                let play = app.buttons["featured.play"].firstMatch
                XCTAssertTrue(play.waitForExistence(timeout: 45))
                if !play.hasFocus { remote.press(.right) }
                XCTAssertTrue(play.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                remote.press(.select)

                let first = app.buttons["switch.S1 E1"].firstMatch
                let second = app.buttons["switch.S1 E2"].firstMatch
                let retry = app.buttons["Try Again"].firstMatch
                var previousProgress: Int?
                for retrySwitch in [false, true] {
                    openEpisodes(in: app)
                    XCTAssertTrue(first.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    XCTAssertTrue(first.isSelected)
                    let value = try XCTUnwrap(first.value as? String)
                    let progress = try XCTUnwrap(Int(value.filter(\.isNumber)))
                    XCTAssertGreaterThan(progress, 0, "Start with a resumable episode.")
                    if let previousProgress {
                        // The indicator rounds to a percentage of the 25-minute fixture.
                        XCTAssertEqual(progress, previousProgress, accuracy: 1)
                    }
                    previousProgress = progress
                    record(retrySwitch ? "Restored first episode" : "Playing first episode")
                    remote.press(.down)
                    XCTAssertTrue(second.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                    remote.press(.select)
                    XCTAssertTrue(retry.waitForExistence(timeout: 10))
                    if retrySwitch {
                        if !retry.hasFocus { remote.press(.right) }
                        XCTAssertTrue(retry.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                        remote.press(.select)
                    } else {
                        record("Failed episode switch")
                        remote.press(.menu)
                    }
                    XCTAssertTrue(retry.waitForNonExistence(timeout: 5))
                }
                openEpisodes(in: app)
                XCTAssertTrue(second.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                XCTAssertTrue(second.isSelected)
                record("Playing second episode after retry")
                remote.press(.menu)
                XCTAssertTrue(second.waitForNonExistence(timeout: 5))
                remote.press(.menu)
                XCTAssertTrue(play.waitForExistence(timeout: 10))
            #endif
        }

        func testRemoteGuide() throws {
            let app = try launch(live: true)
            let remote = XCUIRemote.shared
            let guide = app.buttons["guide.open"]
            XCTAssertTrue(guide.waitForExistence(timeout: 45))
            record("Remote live tab")
            // The live tab starts in the sidebar. The guide is beside Search.
            let search = app.buttons["live.search"].firstMatch
            for _ in 0..<4 where !guide.hasFocus {
                if app.buttons["channel.Field One"].firstMatch.hasFocus {
                    remote.press(.up)
                } else {
                    remote.press(.right)
                }
                if search.hasFocus { remote.press(.right) }
            }
            XCTAssertTrue(guide.hasFocus)
            remote.press(.select)
            let station = app.buttons["station.Field One"].firstMatch
            XCTAssertTrue(station.waitForExistence(timeout: 12))
            XCTAssertTrue(station.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            record("TV timeline")
            remote.press(.right)
            XCTAssertTrue(station.hasFocus)
            record("Remote later")
            remote.press(.left)
            record("Remote now")
            XCTAssertTrue(station.hasFocus)
            // The first row alone cannot distinguish restoration from
            // falling back to the start of the current group.
            for name in ["Field One", "Alpine"] {
                if name == "Alpine" { remote.press(.down) }
                let selected = app.buttons["station." + name].firstMatch
                XCTAssertTrue(selected.wait(for: \.hasFocus, toEqual: true, timeout: 5), name)
                remote.press(.select)
                XCTAssertTrue(app.buttons["playback.close"].waitForExistence(timeout: 35))
                XCTAssertTrue(app.buttons["playback.close"].wait(for: \.isHittable, toEqual: true, timeout: 10))
                record("TV playback – " + name)
                remote.press(.menu)
                XCTAssertTrue(selected.waitForExistence(timeout: 10))
                let restored = selected.wait(for: \.hasFocus, toEqual: true, timeout: 5)
                record("Restored station – " + name)
                XCTAssertTrue(restored, name)
            }
            remote.press(.menu)
            XCTAssertTrue(guide.waitForExistence(timeout: 8))
            let channel = app.buttons["channel.Alpine"].firstMatch
            XCTAssertTrue(channel.wait(for: \.hasFocus, toEqual: true, timeout: 5))
            record("Back to channels")
        }
    #endif

    #if os(iOS) && targetEnvironment(simulator)
        func testXtreamGuide() {
            continueAfterFailure = false
            let german = UIDevice.current.userInterfaceIdiom == .pad
            let app = XCUIApplication()
            app.launchArguments = [
                "-setup.hasConnectedSource", "NO", "-AppleLanguages", german ? "(en)" : "(de)",
                "-language.interface", german ? "de" : "en",
            ]
            app.launch()
            // On a compact phone at large text sizes, both the first source
            // and rows inside the sign-in form can start outside the viewport.
            func reveal(_ element: XCUIElement) {
                for _ in 0..<6 {
                    if element.exists && element.isHittable { return }
                    if element.exists && element.frame.midY < app.frame.midY { app.swipeDown() }
                    else { app.swipeUp() }
                }
                XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 5))
            }
            let live = app.buttons["welcome.live"].firstMatch
            XCTAssertTrue(live.waitForExistence(timeout: 45))
            reveal(live)
            live.tap()
            app.buttons["Xtream Codes"].firstMatch.tap()

            let address = app.textFields["source.server"].firstMatch
            let username = app.textFields[german ? "Benutzername" : "Username"].firstMatch
            let password = app.secureTextFields["source.password"].firstMatch
            let link = app.buttons["source.guideLink"].firstMatch
            let guide = app.secureTextFields["source.guide"].firstMatch
            let confirmation = german ? "Programm-Adresse eingegeben" : "Guide address entered"
            func deferPasswordSaving(timeout: TimeInterval) {
                // iOS may ask to save the fictional sign-in when the guide covers the form.
                let prompts = UIDevice.current.userInterfaceIdiom == .pad ? app.alerts : app.sheets
                let prompt = prompts.matching(NSPredicate(format: "label IN %@",
                    ["Save Password?", "Passwort sichern?"])).firstMatch
                if prompt.waitForExistence(timeout: timeout) {
                    let later = prompt.buttons.matching(NSPredicate(format: "label IN %@",
                        ["Not Now", "Later", "Später"])).firstMatch
                    XCTAssertTrue(later.wait(for: \.isHittable, toEqual: true, timeout: 5))
                    later.tap()
                    XCTAssertTrue(prompt.waitForNonExistence(timeout: 5))
                }
            }
            func enterGuide(_ text: String, expectedValue: String, afterPassword: Bool = false) {
                reveal(link)
                XCTAssertTrue((link.value as? String ?? "").isEmpty)
                link.tap()
                XCTAssertTrue(guide.waitForExistence(timeout: 10))
                if afterPassword { deferPasswordSaving(timeout: 10) }
                XCTAssertTrue(guide.wait(for: \.isHittable, toEqual: true, timeout: 8))
                XCTAssertFalse(password.exists)
                guide.tap()
                XCTAssertFalse(app.buttons["GenerateStrongPasswordButton"].firstMatch.waitForExistence(timeout: 3))
                guide.typeText(text + "\n")
                record(expectedValue.isEmpty ? "Blank optional guide" : "Optional guide")
                app.navigationBars[german ? "Programm" : "Guide"].buttons.firstMatch.tap()
                deferPasswordSaving(timeout: 3)
                XCTAssertTrue(link.waitForExistence(timeout: 8))
                XCTAssertEqual(link.value as? String ?? "", expectedValue)
            }

            // Exercise both orders without sending a request to a provider.
            let example = "https://example.invalid/guide.xml"
            if german {
                enterGuide(example, expectedValue: confirmation)
            } else {
                enterGuide(" ", expectedValue: "")
                record("Provider guide")
            }
            reveal(address)
            address.tap()
            address.typeText("https://example.invalid")
            reveal(username)
            username.tap()
            username.typeText("viewer")
            XCTAssertEqual(app.secureTextFields.count, 1)
            reveal(password)
            password.tap()
            XCTAssertFalse(app.buttons["GenerateStrongPasswordButton"].firstMatch.waitForExistence(timeout: 4))
            password.typeText("demo\n")
            if !german { enterGuide(example, expectedValue: confirmation, afterPassword: true) }
            XCTAssertEqual(link.value as? String, confirmation)
            XCTAssertEqual(username.value as? String, "viewer")
            let connect = app.buttons[german ? "Verbinden" : "Connect"].firstMatch
            reveal(connect)
            XCTAssertTrue(connect.isEnabled)
            record("Guide and existing sign-in")
        }

        func testEntryScreens() throws {
            try checkEntries(german: true)
        }

        func testEnglishEntryScreens() throws {
            try checkEntries(german: false)
        }

        private func checkEntries(german: Bool) throws {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = [
                "--local-fixtures", "--muted", "-browse.rotate", "NO",
                "-AppleLanguages", german ? "(en)" : "(de)", "-language.interface", german ? "de" : "en",
            ]
            app.launch()
            let home = german ? "Startseite" : "Home"
            let library = german ? "Mediathek" : "Library"
            let live = german ? "Live-TV" : "Live TV"
            let sources = german ? "Quellen" : "Sources"
            var anchor: CGPoint?
            func capture(_ name: String, _ title: String, _ element: String) {
                XCTAssertTrue(app.buttons[element].firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 45))
                record((german ? "" : "English ") + name)
                let tab = app.buttons[title].firstMatch
                XCTAssertGreaterThan(tab.frame.midY, app.frame.midY, title)
                let button = app.navigationBars[title].buttons[sources].firstMatch
                guard button.isHittable else { return XCTFail("Missing Sources on \(title)") }
                let point = CGPoint(x: button.frame.maxX, y: button.frame.midY)
                if let anchor {
                    XCTAssertEqual(point.x, anchor.x, accuracy: 2)
                    XCTAssertEqual(point.y, anchor.y, accuracy: 2)
                } else {
                    anchor = point
                }
                if german {
                    button.tap()
                    let done = app.navigationBars[sources].buttons["Fertig"].firstMatch
                    XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 10))
                    done.tap()
                    XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 10))
                }
            }
            capture("Home", home, "featured.play")
            app.buttons[library].firstMatch.tap()
            capture("Library", library, "library.sort")
            app.buttons[german ? "Serien" : "TV Shows"].firstMatch.tap()
            XCTAssertTrue(app.buttons["North Lake"].firstMatch.waitForExistence(timeout: 10))
            app.buttons[live].firstMatch.tap()
            capture("Live", live, "guide.open")
            app.buttons["guide.open"].firstMatch.tap()
            let close = app.buttons["guide.close"].firstMatch
            XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 10))
            record(german ? "Guide" : "English Guide")
            close.tap()
            XCTAssertTrue(app.buttons["guide.open"].firstMatch.waitForExistence(timeout: 10))
            app.buttons[library].firstMatch.tap()
            XCTAssertTrue(app.buttons["North Lake"].firstMatch.waitForExistence(timeout: 10))
            app.buttons[home].firstMatch.tap()
            XCTAssertTrue(app.buttons["featured.play"].firstMatch.waitForExistence(timeout: 10))
        }

        func testLibraryToolbar() throws {
            let app = try launch()
            XCTAssertTrue(app.buttons["featured.play"].firstMatch.waitForExistence(timeout: 45))
            app.buttons["Library"].firstMatch.tap()
            let bar = app.navigationBars["Library"].firstMatch
            let collections = bar.buttons["Collections"].firstMatch
            XCTAssertTrue(collections.wait(for: \.isHittable, toEqual: true, timeout: 10))
            collections.tap()
            let list = app.navigationBars["Collections"].firstMatch
            XCTAssertTrue(list.waitForExistence(timeout: 8))
            list.buttons.firstMatch.tap()
            let surprise = bar.buttons["library.surprise"].firstMatch
            XCTAssertTrue(surprise.wait(for: \.isHittable, toEqual: true, timeout: 8))
            surprise.tap()
            let sheet = app.navigationBars["Surprise Me"].firstMatch
            XCTAssertTrue(sheet.waitForExistence(timeout: 8))
            sheet.buttons["Done"].firstMatch.tap()
            XCTAssertTrue(collections.wait(for: \.isHittable, toEqual: true, timeout: 8))
            XCTAssertTrue(app.buttons["Alpine Light"].firstMatch.exists)
        }

        func testGermanLiveControls() throws {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = [
                "--local-fixtures", "--live-tab", "--muted", "-AppleLanguages", "(en)", "-language.interface", "de",
            ]
            app.launch()
            let station = app.buttons["channel.Field One"].firstMatch
            XCTAssertTrue(station.wait(for: \.isHittable, toEqual: true, timeout: 30))
            station.tap()
            let toggle = app.buttons["playback.toggle"].firstMatch
            XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 35))
            toggle.tap()
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Abspielen", timeout: 8))
            if UIDevice.current.userInterfaceIdiom == .phone {
                XCTAssertFalse(app.buttons["playback.browse"].exists)
                XCTAssertEqual(app.buttons["portrait.groups"].firstMatch.label, "Alle Gruppen")
                record("Deutsche Senderliste")
            } else {
                XCTAssertEqual(app.buttons["playback.browse"].firstMatch.label, "Sender")
            }
            XCTAssertTrue(app.buttons["Vorheriger Sender"].firstMatch.isHittable)
            XCTAssertTrue(app.buttons["Nächster Sender"].firstMatch.isHittable)
            // Simulator may omit the system volume slider.
            if app.sliders.firstMatch.exists {
                XCTAssertEqual(app.sliders.firstMatch.label, "Lautstärke")
            }
            app.buttons["playback.close"].firstMatch.tap()
            XCTAssertTrue(station.wait(for: \.isHittable, toEqual: true, timeout: 10))
        }

        func testGermanPreferences() throws {
            checkPreferences(german: true)
        }

        func testEnglishPreferences() throws {
            checkPreferences(german: false)
        }

        private func checkPreferences(german: Bool) {
            continueAfterFailure = false
            let app = XCUIApplication()
            // Restore an empty profile after setup. Keep the system language opposite to Kater's.
            app.launchArguments = [
                "-setup.hasConnectedSource", "YES", "-AppleLanguages", german ? "(en)" : "(de)",
                "-language.interface", german ? "de" : "en",
            ]
            app.launch()
            let settings = german ? "Profile & Einstellungen" : "Profiles & Settings"
            let preferences = german ? "Einstellungen" : "Settings"
            let done = german ? "Fertig" : "Done"
            let profiles = german ? "Profile" : "Profiles"
            let playback = german ? "Wiedergabe" : "Playback"
            let services = german ? "Dienste und Datenschutz" : "Services & Privacy"

            func reveal(_ element: XCUIElement, forTap: Bool = true) {
                // Large Dynamic Type can put the next row beyond the loaded cells in a Form.
                for _ in 0..<6 {
                    if element.exists && (!forTap || element.isHittable) { return }
                    if element.exists && element.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
                }
                XCTAssertTrue(element.wait(for: forTap ? \.isHittable : \.exists, toEqual: true, timeout: 5))
            }
            func open(_ title: String, from link: String? = nil, capture: Bool = true) {
                let name = link ?? title
                let button = app.buttons[name].firstMatch
                reveal(button)
                button.tap()
                XCTAssertTrue(app.navigationBars[title].firstMatch.waitForExistence(timeout: 10), title)
                // A dotted identifier becomes a file extension and bypasses the PNG export filter.
                if capture { record(name.contains(".") ? title : name) }
            }
            func back(_ title: String, to parent: String) {
                app.navigationBars[title].buttons.firstMatch.tap()
                XCTAssertTrue(app.navigationBars[parent].firstMatch.waitForExistence(timeout: 10), parent)
            }
            func dismiss(_ title: String, cancelling: Bool = false) {
                let bar = app.navigationBars[title].firstMatch
                let cancel = german ? "Abbrechen" : "Cancel"
                bar.buttons[cancelling ? cancel : done].firstMatch.tap()
                XCTAssertTrue(bar.waitForNonExistence(timeout: 10), title)
            }

            let entry = app.buttons[settings].firstMatch
            XCTAssertTrue(entry.waitForExistence(timeout: 60))
            record("No remaining sources")
            if !entry.isHittable {
                reveal(entry)
                record("Profiles and files")
            }
            open(preferences, from: settings)
            let provider = app.buttons["source.provider.Jellyfin"].firstMatch
            XCTAssertFalse(provider.exists)
            XCTAssertTrue(app.buttons[profiles].firstMatch.isHittable)
            record("Settings before connecting")
            open(profiles)
            let main = app.buttons[german ? "Hauptprofil" : "Main Profile"].firstMatch
            XCTAssertTrue(main.waitForExistence(timeout: 10))
            XCTAssertTrue(main.isSelected)
            let editor = german ? "Profil" : "Profile"
            open(editor, from: german ? "Aktuelles Profil bearbeiten" : "Edit Current Profile")
            back(editor, to: profiles)
            open(editor, from: german ? "Profil erstellen" : "Create Profile")
            let save = app.buttons[german ? "Profil sichern" : "Save Profile"].firstMatch
            reveal(save, forTap: false)
            XCTAssertFalse(save.isEnabled)
            back(editor, to: profiles)
            XCTAssertTrue(main.isSelected)
            back(profiles, to: preferences)

            open(playback)
            let sections = german
                ? ["Automatische Wiedergabe", "Ton und Untertitel", "Player und Streaming"]
                : ["Autoplay", "Audio & Subtitles", "Player & Streaming"]
            let values = german
                ? [("Countdown", "10 Sekunden", "15 Sekunden"), ("Untertitel", "Jellyfin-Standard", "Nur erzwungene"),
                   ("Player", "Automatisch", "Nur AVPlayer")]
                : [("Countdown", "10 seconds", "15 seconds"), ("Subtitles", "Jellyfin default", "Forced only"),
                   ("Player", "Automatic", "AVPlayer only")]
            for (title, option) in zip(sections, values) {
                open(title)
                let row = app.buttons[option.0].firstMatch
                reveal(row)
                XCTAssertEqual(row.value as? String, option.1)
                for expected in [option.2, option.1] {
                    row.tap()
                    let choice = app.buttons[expected].firstMatch
                    XCTAssertTrue(choice.waitForExistence(timeout: 5), expected)
                    choice.tap()
                    XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 5))
                    XCTAssertEqual(row.value as? String, expected)
                    if expected == option.2 {
                        record(title + " selection")
                        back(title, to: playback)
                        open(title, capture: false)
                        reveal(row)
                        XCTAssertEqual(row.value as? String, expected)
                    }
                }
                back(title, to: playback)
            }
            back(playback, to: preferences)
            let language = german ? "Sprache" : "Language"
            open(language)
            reveal(app.switches["language.originals"].firstMatch, forTap: false)
            back(language, to: preferences)
            let home = german ? "Startseite und Suche" : "Home & Search"
            open(home)
            reveal(app.switches["settings.hideSpoilers"].firstMatch, forTap: false)
            back(home, to: preferences)

            open(services)
            open("Trakt")
            back("Trakt", to: services)
            let privacy = german ? "Datenschutz in Kater" : "Privacy in Kater"
            open(privacy, from: "privacy.open")
            dismiss(privacy)
            XCTAssertTrue(app.navigationBars[services].firstMatch.waitForExistence(timeout: 10))
            back(services, to: preferences)
            let report = german ? "Wiedergabebericht" : "Playback Report"
            reveal(app.buttons[report].firstMatch)
            record("Settings")
            open(report)
            dismiss(report)
            XCTAssertTrue(app.navigationBars[preferences].firstMatch.waitForExistence(timeout: 10))
            if german {
                dismiss(preferences)
                reveal(entry)
                open(preferences, from: settings)
                checkProviderEntry(app, provider: provider, preferences: preferences, reveal: reveal)
            }
            dismiss(preferences)

            let files = german ? "Dateien" : "Files"
            open(files, from: german ? "Dateien & Ordner" : "Files & Folders")
            // Cancel each empty form without starting discovery or opening a file picker.
            for kind in ["SMB", "NFS", "WebDAV"] {
                let link = "files." + kind.lowercased()
                if kind == "SMB" && !app.buttons[link].firstMatch.exists { continue }
                open(kind, from: link)
                let connect = app.navigationBars[kind].buttons[german ? "Verbinden" : "Connect"].firstMatch
                XCTAssertTrue(connect.waitForExistence(timeout: 10))
                XCTAssertFalse(connect.isEnabled)
                dismiss(kind, cancelling: true)
                XCTAssertTrue(app.navigationBars[files].firstMatch.waitForExistence(timeout: 10))
            }
            dismiss(files)
            reveal(entry)
            if german && UIDevice.current.userInterfaceIdiom == .phone {
                app.terminate()
                app.launchArguments = ["-setup.hasConnectedSource", "NO", "-AppleLanguages", "(en)", "-language.interface", "de"]
                app.launch()
                let gear = app.buttons["welcome.settings"].firstMatch
                XCTAssertTrue(app.buttons.firstMatch.waitForExistence(timeout: 45))
                reveal(gear)
                gear.tap()
                XCTAssertTrue(app.navigationBars[preferences].firstMatch.waitForExistence(timeout: 10))
                checkProviderEntry(app, provider: provider, preferences: preferences, reveal: reveal, firstSetup: true)
                app.buttons["Fertig"].firstMatch.tap()
                XCTAssertTrue(gear.wait(for: \.isHittable, toEqual: true, timeout: 10))
            }
        }

        private func checkProviderEntry(_ app: XCUIApplication, provider: XCUIElement, preferences: String,
                                        reveal: (XCUIElement, Bool) -> Void, firstSetup: Bool = false) {
            let sources = app.descendants(matching: .any)["Quellen"].firstMatch
            let address = app.textFields["source.server"].firstMatch
            let password = app.secureTextFields["source.password"].firstMatch
            let next = app.buttons["setup.continue"].firstMatch
            let previous = app.buttons["Zurück"].firstMatch

            func openSource() {
                reveal(sources, true)
                sources.tap()
                reveal(provider, true)
                // A partially visible row can report a hit point on the disclosure above it.
                if provider.frame.midY > app.frame.maxY - 44 {
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
                    start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -220)),
                                withVelocity: .slow, thenHoldForDuration: 0.25)
                    reveal(provider, true)
                }
                record("Sources in Settings")
                provider.tap()
                if !address.waitForExistence(timeout: 2) { app.swipeDown() }
                reveal(address, true)
            }
            func returnToSources() {
                previous.tap()
                XCTAssertTrue(app.navigationBars[preferences].firstMatch.waitForExistence(timeout: 10))
                reveal(provider, true)
                record("Back to expanded Sources")
                // At accessibility sizes the disclosure above Jellyfin can be
                // outside the loaded rows. Scroll back toward it first.
                for _ in 0..<4 where !sources.exists {
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                    start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 160)),
                                withVelocity: .slow, thenHoldForDuration: 0.1)
                }
                reveal(sources, true)
                sources.tap()
                XCTAssertTrue(provider.waitForNonExistence(timeout: 10))
                reveal(app.staticTexts["sources.version"].firstMatch, false)
            }

            openSource()
            if firstSetup {
                reveal(next, false)
                XCTAssertFalse(password.exists)
                reveal(address, true)
                address.tap()
                address.typeText("https://example.invalid\n")
                reveal(password, false)
                previous.tap()
                if !address.waitForExistence(timeout: 2) { app.swipeDown() }
                reveal(address, true)
                XCTAssertTrue(next.isEnabled)
            } else {
                XCTAssertFalse(next.exists)
                reveal(password, false)
            }
            returnToSources()
        }
    #endif

    #if os(iOS) && targetEnvironment(simulator)
        func testSavedConnection() {
            continueAfterFailure = false
            let german = UIDevice.current.userInterfaceIdiom == .pad
            let app = XCUIApplication()
            app.launchArguments = [
                "--lineup-fixture", "--live-tab",
                "-AppleLanguages", german ? "(en)" : "(de)", "-language.interface", german ? "de" : "en",
            ]
            app.launch()
            // At accessibility sizes several rows start below the compact sheet.
            func reveal(_ element: XCUIElement) {
                for _ in 0..<3 {
                    if element.wait(for: \.isHittable, toEqual: true, timeout: 2) { return }
                    app.collectionViews.firstMatch.swipeUp(velocity: .slow)
                }
                XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 4))
            }
            let sources = app.navigationBars[german ? "Live-TV" : "Live TV"]
                .buttons[german ? "Quellen" : "Sources"].firstMatch
            XCTAssertTrue(sources.wait(for: \.isHittable, toEqual: true, timeout: 45))
            sources.tap()
            let playlist = app.buttons["source.provider.M3U"].firstMatch
            reveal(playlist)
            playlist.tap()
            let saved = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "example.invalid")).firstMatch
            reveal(saved)
            saved.tap()
            let edit = app.buttons[german ? "Verbindung bearbeiten" : "Edit Connection"].firstMatch
            reveal(edit)
            edit.tap()

            let save = app.buttons[german ? "Änderungen sichern" : "Save Changes"].firstMatch
            let add = app.buttons[german ? "Verbindung hinzufügen" : "Add Connection"].firstMatch
            let remember = app.switches[german ? "Auf diesem Gerät merken" : "Remember on this device"].firstMatch
            let back = app.navigationBars["M3U"].buttons[german ? "Zurück" : "Back"].firstMatch
            reveal(remember)
            XCTAssertEqual(remember.value as? String, "0")
            reveal(save)
            XCTAssertTrue(save.isEnabled, "The existing playlist address should still be set.")
            XCTAssertFalse(add.exists)
            record("Editing the selected connection")

            back.tap()
            reveal(add)
            XCTAssertTrue(saved.exists)
            add.tap()
            let connect = app.buttons[german ? "Verbinden" : "Connect"].firstMatch
            reveal(remember)
            XCTAssertEqual(remember.value as? String, "1")
            if !connect.exists { app.collectionViews.firstMatch.swipeUp(velocity: .slow) }
            XCTAssertTrue(connect.waitForExistence(timeout: 8))
            XCTAssertFalse(connect.isEnabled, "A new connection needs its own playlist address.")
            XCTAssertFalse(save.exists)
            record("Adding a separate connection")
            back.tap()
            reveal(saved)
        }

        func testHomePreviewsThreeFavouritesAndOpensTheRest() throws {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = ["--lineup-fixture", "--live-tab", "-AppleLanguages", "(de)", "-language.interface", "en"]
            app.launch()
            for name in ["Field 1 HD", "Field 2 HD", "Field 3 4K", "Field 4 HD"] {
                let star = app.buttons["Add \(name) to favourites"].firstMatch
                XCTAssertTrue(star.waitForExistence(timeout: 90))
                if !star.isHittable { app.swipeUp() }
                star.tap()
                XCTAssertTrue(app.buttons["Remove \(name) from favourites"].firstMatch.waitForExistence(timeout: 8))
            }
            app.buttons["Home"].firstMatch.tap()
            let all = app.buttons["home.allFavourites"].firstMatch
            let fourth = app.buttons["channel.Field 4 HD"].firstMatch
            XCTAssertTrue(all.waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["channel.Field 3 4K"].firstMatch.exists)
            XCTAssertFalse(fourth.exists)
            record("Three of four favourites")
            all.tap()
            XCTAssertTrue(fourth.waitForExistence(timeout: 8))
            record("All four favourites")
            app.buttons["Remove Field 1 HD from favourites"].firstMatch.tap()
            XCTAssertTrue(app.buttons["channel.Field 1 HD"].firstMatch.waitForNonExistence(timeout: 8))
            app.navigationBars["Favourite Channels"].buttons.firstMatch.tap()
            XCTAssertTrue(app.staticTexts["Favourite Channels"].firstMatch.waitForExistence(timeout: 8))
            XCTAssertFalse(all.exists)
            XCTAssertTrue(fourth.exists)
        }

        func testOnlyFavouritesOnHome() throws {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = ["--lineup-fixture", "-AppleLanguages", "(de)", "-language.interface", "en"]
            app.launch()
            let live = app.buttons["Live TV"].firstMatch
            let first = app.buttons["channel.Field 1 HD"].firstMatch
            let second = app.buttons["channel.Field 2 HD"].firstMatch
            let row = app.staticTexts["Favourite Channels"].firstMatch
            let play = app.buttons["featured.play"].firstMatch
            func checkEmpty() {
                XCTAssertFalse(play.exists)
                XCTAssertFalse(row.exists)
                XCTAssertFalse(app.staticTexts["Live Now"].exists)
                XCTAssertFalse(first.exists)
                XCTAssertFalse(second.exists)
            }
            XCTAssertTrue(live.wait(for: \.isHittable, toEqual: true, timeout: 90))
            checkEmpty()
            record("Home without stars")
            live.tap()
            let add = app.buttons["Add Field 2 HD to favourites"].firstMatch
            XCTAssertTrue(add.wait(for: \.isHittable, toEqual: true, timeout: 15))
            XCTAssertTrue(first.exists)
            add.tap()
            let remove = app.buttons["Remove Field 2 HD from favourites"].firstMatch
            XCTAssertTrue(remove.waitForExistence(timeout: 8))
            app.buttons["Home"].firstMatch.tap()
            XCTAssertTrue(row.waitForExistence(timeout: 8))
            XCTAssertTrue(play.exists)
            XCTAssertTrue(second.exists)
            XCTAssertFalse(first.exists)
            record("Home with one star")
            remove.tap()
            XCTAssertTrue(row.waitForNonExistence(timeout: 8))
            checkEmpty()
            record("Last star removed")
            live.tap()
            XCTAssertTrue(add.waitForExistence(timeout: 10))
            XCTAssertTrue(first.exists)
            XCTAssertTrue(second.exists)
        }
    #endif

    func testLiveLineup() throws {
        #if targetEnvironment(simulator)
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = ["--lineup-fixture", "--live-tab", "-AppleLanguages", "(en)"]
            app.launch()
            let first = app.buttons["channel.Field 1 HD"].firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 90))
            XCTAssertFalse(app.buttons["featured.play"].exists)
            XCTAssertFalse(app.buttons["channel.### League HD/4K ###"].exists)
            record("Channel browser")
            if !app.buttons["live.groups"].exists {
                XCTAssertTrue(app.buttons["live.pinned.DE| League HD/4K"].firstMatch.exists)
                XCTAssertTrue(app.buttons["live.group.DE| League HD/4K"].firstMatch.waitForExistence(timeout: 8))
            }
            #if os(iOS)
                let picker = app.buttons["live.groups"]
                if picker.exists { picker.tap() }
                let search = app.textFields["live.groupSearch"].firstMatch
                XCTAssertTrue(search.waitForExistence(timeout: 10))
                search.tap()
                search.typeText("AT League")
                let group = app.buttons["live.group.AT| League HD/4K"].firstMatch
                XCTAssertTrue(group.waitForExistence(timeout: 8))
                record("Group search")
                group.tap()
                app.buttons["live.search"].firstMatch.tap()
                let channels = app.textFields["live.query"].firstMatch
                XCTAssertTrue(channels.waitForExistence(timeout: 8))
                channels.tap()
                channels.typeText("de league 3 uhd")
                let result = app.buttons["channel.Field 3 4K"].firstMatch
                XCTAssertTrue(result.waitForExistence(timeout: 10))
                record("Quality search")
                app.buttons["live.search"].firstMatch.tap()
                app.buttons["guide.open"].firstMatch.tap()
                XCTAssertTrue(app.buttons["station.Field 1 HD"].firstMatch.waitForExistence(timeout: 12))
                record("Scoped guide")
                app.buttons["guide.close"].firstMatch.tap()
                XCTAssertTrue(first.waitForExistence(timeout: 10))
            #else
                XCTAssertTrue(app.buttons["guide.open"].exists)
                XCTAssertTrue(app.buttons["live.shortcut.favourites"].exists)
                let remote = XCUIRemote.shared
                let channel = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'channel.' AND hasFocus == YES"))
                for _ in 0..<3 where channel.count == 0 {
                    remote.press(.right)
                    if app.buttons["live.search"].hasFocus { remote.press(.down) }
                }
                record("Remote focus")
                XCTAssertEqual(channel.count, 1)
                let initial = channel.firstMatch.identifier
                remote.press(.down)
                XCTAssertEqual(channel.count, 1)
                XCTAssertNotEqual(channel.firstMatch.identifier, initial)
                remote.press(.up)
                XCTAssertTrue(app.buttons[initial].firstMatch.wait(for: \.hasFocus, toEqual: true, timeout: 6))
                XCTAssertFalse(app.buttons["playback.close"].exists)
            #endif
        #else
            throw XCTSkip("Synthetic lineup requires Simulator.")
        #endif
    }

    #if targetEnvironment(simulator)
        /// Requires the hybrid project and scripts/provider.py.
        func testLiveAudioTiming() throws {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = ["--local-fixtures", "--muted", "-playback.avPlayerOnly", "NO"]
            #if os(tvOS)
                app.launchArguments += ["--live-tab", "-AppleLanguages", "(de)", "-language.interface", "en"]
                let field = app.buttons["channel.Field One"].firstMatch
            #else
                app.launchArguments += ["--live-tab", "-AppleLanguages", "(en)", "-language.interface", "de"]
                let field = app.buttons["channel.Field One"].firstMatch
            #endif
            app.launch()
            let options = app.buttons["playback.options"].firstMatch
            let earlier = app.buttons["timing.earlier"].firstMatch
            let later = app.buttons["timing.later"].firstMatch
            let secondLater = app.buttons["timing.secondLater"].firstMatch
            let secondEarlier = app.buttons["timing.secondEarlier"].firstMatch
            let reset = app.buttons["timing.reset"].firstMatch
            func checkOffset(_ ms: Int) {
                let spoken = secondLater.value as? String ?? ""
                XCTAssertEqual(spoken.filter(\.isNumber), String(ms), spoken)
            }
            XCTAssertTrue(field.waitForExistence(timeout: 45))
            #if os(tvOS)
                let remote = XCUIRemote.shared
                for _ in 0..<4 where !field.hasFocus {
                    remote.press(.right)
                    if app.buttons["live.search"].firstMatch.hasFocus { remote.press(.down) }
                }
                XCTAssertTrue(field.hasFocus)
                remote.press(.select)
                XCTAssertTrue(options.waitForExistence(timeout: 40))
                let browse = app.buttons["playback.browse"].firstMatch
                // tvOS gives the native menu's inner view focus.
                let menuFocus = options.otherElements.firstMatch
                var onOptions: Bool { options.hasFocus || (menuFocus.exists && menuFocus.hasFocus) }
                if !onOptions && !browse.hasFocus && !app.buttons["playback.close"].hasFocus {
                    remote.press(.up)
                }
                if app.buttons["playback.close"].hasFocus { remote.press(.right) }
                if browse.hasFocus { remote.press(.right) }
                record("TV live focus")
                XCTAssertTrue(onOptions)
                remote.press(.select)
                record("TV live options")
                remote.press(.select)
                XCTAssertTrue(earlier.wait(for: \.hasFocus, toEqual: true, timeout: 8), app.debugDescription)
                remote.press(.right)
                XCTAssertTrue(later.hasFocus)
                remote.press(.select)
                XCTAssertTrue(reset.wait(for: \.isEnabled, toEqual: true, timeout: 5))
                record("TV audio timing")
                remote.press(.left)
                XCTAssertTrue(earlier.hasFocus)
                remote.press(.select)
                XCTAssertTrue(reset.wait(for: \.isEnabled, toEqual: false, timeout: 5))
                remote.press(.right)
                remote.press(.down)
                XCTAssertTrue(secondLater.wait(for: \.hasFocus, toEqual: true, timeout: 5))
                for _ in 0..<10 { remote.press(.select) }
                checkOffset(10_000)
                record("TV ten seconds")
                remote.press(.up)
                XCTAssertTrue(later.hasFocus)
                remote.press(.select)
                checkOffset(10_050)
                remote.press(.left)
                remote.press(.down)
                XCTAssertTrue(secondEarlier.hasFocus)
                remote.press(.select)
                checkOffset(9_050)
                remote.press(.right)
                XCTAssertTrue(reset.hasFocus)
                remote.press(.select)
                XCTAssertTrue(reset.wait(for: \.isEnabled, toEqual: false, timeout: 5))
                remote.press(.menu)
                XCTAssertTrue(options.waitForExistence(timeout: 5))
                remote.press(.menu)
                XCTAssertTrue(field.wait(for: \.hasFocus, toEqual: true, timeout: 8))
                record("TV audio return")
            #else
                func adjust() {
                    XCTAssertTrue(options.wait(for: \.isHittable, toEqual: true, timeout: 40))
                    options.tap()
                    let menu = app.buttons["live.timing"].firstMatch
                    XCTAssertTrue(menu.waitForExistence(timeout: 8))
                    menu.tap()
                    XCTAssertTrue(later.wait(for: \.isHittable, toEqual: true, timeout: 10))
                    XCTAssertEqual(later.label, "Später")
                }
                field.tap()
                adjust()
                XCTAssertFalse(reset.isEnabled)
                later.tap()
                XCTAssertTrue(reset.isEnabled)
                record("Live audio timing")
                if UIDevice.current.userInterfaceIdiom == .phone {
                    XCTAssertGreaterThan(later.frame.minY, app.windows.firstMatch.frame.midY)
                }
                earlier.tap()
                XCTAssertFalse(reset.isEnabled)
                XCTAssertEqual(secondLater.label, "Eine Sekunde später")
                for _ in 0..<10 { secondLater.tap() }
                checkOffset(10_000)
                record("Live ten seconds")
                secondEarlier.tap()
                checkOffset(9_000)
                reset.tap()
                later.tap()
                app.buttons["timing.done"].firstMatch.tap()
                app.buttons["playback.close"].firstMatch.tap()
                XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 10))
                field.tap()
                adjust()
                XCTAssertTrue(reset.isEnabled)
                reset.tap()
                XCTAssertFalse(reset.isEnabled)
                app.buttons["timing.done"].firstMatch.tap()
                options.tap()
                app.buttons["playback.info"].firstMatch.tap()
                XCTAssertTrue(app.staticTexts["Angezeigte Bilder"].firstMatch.waitForExistence(timeout: 8))
                record("Live playback diagnostics")
            #endif
        }
    #endif

    private func liveTitle(_ station: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'live.title' AND label CONTAINS %@", station)).firstMatch
    }

    #if os(iOS) && targetEnvironment(simulator)
        /// Requires the hybrid player and the local synthetic TV provider.
        func testLivePlaybackInfo() throws {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = [
                "--local-fixtures", "--live-tab", "--muted", "-playback.avPlayerOnly", "NO",
                "-AppleLanguages", "(de)", "-language.interface", "en",
            ]
            app.launch()
            let field = app.buttons["channel.Field One"].firstMatch
            XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 45))
            field.tap()
            let toggle = app.buttons["playback.toggle"].firstMatch
            let options = app.buttons["playback.options"].firstMatch
            let info = app.buttons["playback.info"].firstMatch

            func inspect(_ channel: String, paused: Bool, pastFade: Bool = false) {
                XCTAssertTrue(options.wait(for: \.isHittable, toEqual: true, timeout: 40))
                options.tap()
                XCTAssertTrue(info.wait(for: \.isHittable, toEqual: true, timeout: 8))
                if pastFade {
                    // Keep the menu open past the five-second transport fade.
                    Thread.sleep(forTimeInterval: 6)
                    XCTAssertTrue(info.isHittable)
                }
                record("Live menu " + channel)
                info.tap()
                let done = app.buttons["Done"].firstMatch
                XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 8))
                let player = app.staticTexts["Player"].firstMatch
                // At the largest Dynamic Type sizes Audio timing spans several screens,
                // especially on an iPhone SE in landscape. Stop as soon as both rows appear.
                let route = app.staticTexts["MPEG-TS · MPV"].firstMatch
                for _ in 0..<14 {
                    if player.exists && route.exists { break }
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
                    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.29))
                    start.press(forDuration: 0.15, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
                }
                XCTAssertTrue(player.exists)
                XCTAssertTrue(route.exists)
                record("Playback Info " + channel)
                done.tap()
                XCTAssertTrue(player.waitForNonExistence(timeout: 8))
                XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 8))
                XCTAssertEqual(toggle.label, paused ? "Play" : "Pause")
                XCTAssertTrue(liveTitle(channel, in: app).exists)
            }

            let phone = UIDevice.current.userInterfaceIdiom == .phone
            inspect("Field One", paused: false, pastFade: !phone)
            if phone {
                let fullScreen = app.buttons["playback.fullScreen"].firstMatch
                fullScreen.tap()
                XCTAssertTrue(fullScreen.wait(for: \.label, toEqual: "Exit Full Screen", timeout: 8))
                inspect("Field One", paused: false, pastFade: true)
                fullScreen.tap()
                XCTAssertTrue(fullScreen.wait(for: \.label, toEqual: "Full Screen", timeout: 8))
            }
            toggle.tap()
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))
            inspect("Field One", paused: true)
            toggle.tap()
            app.buttons["Next channel"].firstMatch.tap()
            XCTAssertTrue(liveTitle("Alpine", in: app).waitForExistence(timeout: 8))
            inspect("Alpine", paused: false, pastFade: !phone)
            app.buttons["playback.close"].firstMatch.tap()
        }
    #endif

    #if os(iOS)
        private func revealStation(_ row: XCUIElement, in app: XCUIApplication) {
            // At accessibility sizes even the second row can start below the fold.
            for _ in 0..<6 where !row.isHittable {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.53, dy: 0.96))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.53, dy: 0.83))
                from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
            }
            XCTAssertTrue(row.isHittable)
        }

        func testPortraitGroups() throws {
            guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone portrait only") }
            let app = try launch(live: true, english: true)
            let field = app.buttons["channel.Field One"].firstMatch
            XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 45))
            field.tap()
            let toggle = app.buttons["playback.toggle"].firstMatch
            XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 40))
            toggle.tap()
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))
            let groups = app.buttons["portrait.groups"].firstMatch
            let first = app.buttons["portrait.channel.Field One"].firstMatch
            let alpine = app.buttons["portrait.channel.Alpine"].firstMatch
            let browse = app.buttons["playback.browse"].firstMatch
            XCTAssertFalse(browse.exists)
            XCTAssertEqual(groups.label, "All groups")
            record("One channel list")
            groups.tap()
            let travel = app.buttons["Travel"].firstMatch
            XCTAssertTrue(travel.waitForExistence(timeout: 5))
            record("Group choices")
            travel.tap()
            XCTAssertTrue(first.waitForNonExistence(timeout: 5))
            XCTAssertTrue(alpine.wait(for: \.isHittable, toEqual: true, timeout: 5))
            XCTAssertTrue(liveTitle("Field One", in: app).exists)
            XCTAssertFalse(alpine.isSelected)
            XCTAssertEqual(toggle.label, "Play")
            record("Travel while paused")

            let full = app.buttons["playback.fullScreen"].firstMatch
            full.tap()
            XCTAssertTrue(browse.waitForExistence(timeout: 8))
            XCTAssertTrue(groups.waitForNonExistence(timeout: 8))
            record("Landscape browser")
            full.tap()
            XCTAssertTrue(groups.wait(for: \.label, toEqual: "Travel", timeout: 8))
            XCTAssertEqual(toggle.label, "Play")
            app.buttons["portrait.favourites"].firstMatch.tap()
            let clear = app.buttons["portrait.clear"].firstMatch
            XCTAssertTrue(clear.wait(for: \.isHittable, toEqual: true, timeout: 6))
            record("Empty favourites")
            clear.tap()
            XCTAssertTrue(first.wait(for: \.isSelected, toEqual: true, timeout: 6))
            XCTAssertEqual(groups.label, "All groups")
            app.buttons["portrait.search"].firstMatch.tap()
            let query = app.textFields["portrait.searchField"].firstMatch
            XCTAssertTrue(query.waitForExistence(timeout: 5))
            query.tap()
            query.typeText("Alp")
            XCTAssertTrue(first.waitForNonExistence(timeout: 6))
            XCTAssertTrue(alpine.wait(for: \.isHittable, toEqual: true, timeout: 5))
            record("Find Alpine")
            app.buttons["Cancel"].firstMatch.tap()
            XCTAssertTrue(first.wait(for: \.isSelected, toEqual: true, timeout: 6))
            groups.tap()
            travel.tap()
            XCTAssertTrue(first.waitForNonExistence(timeout: 6))
            alpine.tap()
            XCTAssertTrue(alpine.wait(for: \.isSelected, toEqual: true, timeout: 8))
            XCTAssertTrue(liveTitle("Alpine", in: app).waitForExistence(timeout: 8))
            XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 40))
            XCTAssertEqual(groups.label, "Travel")
            alpine.press(forDuration: 0.8)
            let add = app.buttons["Add Favourite"].firstMatch
            XCTAssertTrue(add.waitForExistence(timeout: 5))
            add.tap()
            app.buttons["portrait.favourites"].firstMatch.tap()
            XCTAssertTrue(alpine.wait(for: \.isSelected, toEqual: true, timeout: 6))
            record("Favourite in Travel")
            app.buttons["playback.close"].firstMatch.tap()
            XCTAssertTrue(app.buttons["channel.Alpine"].firstMatch.wait(for: \.isSelected, toEqual: true, timeout: 8))
        }

        func testPortraitChannels() throws {
            guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("iPhone portrait only") }
            let app = try launch(live: true, english: true)
            let field = app.buttons["channel.Field One"].firstMatch
            XCTAssertTrue(field.wait(for: \.isHittable, toEqual: true, timeout: 45))
            field.tap()
            let toggle = app.buttons["playback.toggle"].firstMatch
            XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 40))
            let first = app.buttons["portrait.channel.Field One"].firstMatch
            let alpine = app.buttons["portrait.channel.Alpine"].firstMatch
            let news = app.buttons["portrait.channel.City News"].firstMatch
            XCTAssertTrue(first.wait(for: \.isSelected, toEqual: true, timeout: 8))
            XCTAssertGreaterThan(first.frame.minY, toggle.frame.maxY)
            record("Watch and browse")
            revealStation(alpine, in: app)
            alpine.tap()
            XCTAssertTrue(liveTitle("Alpine", in: app).waitForExistence(timeout: 8))
            XCTAssertTrue(alpine.isSelected)
            if first.exists { XCTAssertFalse(first.isSelected) }
            record("Switch in place")
            revealStation(news, in: app)
            news.tap()
            XCTAssertTrue(liveTitle("City News", in: app).waitForExistence(timeout: 8))
            XCTAssertTrue(news.isSelected)
            XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 40))
            record("Channel without listings")

            let fullScreen = app.buttons["playback.fullScreen"].firstMatch
            XCTAssertEqual(fullScreen.label, "Full Screen")
            toggle.tap()
            XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 8))
            fullScreen.tap()
            XCTAssertTrue(news.waitForNonExistence(timeout: 8))
            XCTAssertTrue(fullScreen.wait(for: \.label, toEqual: "Exit Full Screen", timeout: 8))
            XCTAssertGreaterThan(app.frame.width, app.frame.height)
            XCTAssertEqual(toggle.label, "Play")
            record("Landscape without turning the phone")
            fullScreen.tap()
            XCTAssertTrue(news.wait(for: \.isSelected, toEqual: true, timeout: 8))
            XCTAssertLessThan(app.frame.width, app.frame.height)
            XCTAssertEqual(toggle.label, "Play")
            toggle.tap()
            defer { XCUIDevice.shared.orientation = .portrait }
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(news.waitForNonExistence(timeout: 8))
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(news.wait(for: \.isSelected, toEqual: true, timeout: 8))
            app.buttons["Previous channel"].firstMatch.tap()
            XCTAssertTrue(alpine.wait(for: \.isSelected, toEqual: true, timeout: 8))
            XCTAssertTrue(toggle.wait(for: \.isHittable, toEqual: true, timeout: 40))
            app.buttons["playback.close"].firstMatch.tap()
            let returned = app.buttons["channel.Alpine"].firstMatch
            XCTAssertTrue(returned.wait(for: \.isSelected, toEqual: true, timeout: 8))
            record("Back to Alpine")
        }
    #endif

    #if os(iOS) && targetEnvironment(simulator)
        func testCatchUp() {
            continueAfterFailure = false
            let phone = UIDevice.current.userInterfaceIdiom == .phone
            let german = !phone
            XCUIDevice.shared.orientation = .portrait
            let app = XCUIApplication()
            app.launchArguments = [
                "--local-fixtures", "--live-tab", "--muted", "--catch-up-fixture",
                "-AppleLanguages", german ? "(en)" : "(de)", "-language.interface", german ? "de" : "en",
            ]
            app.launch()
            let station = app.buttons["channel.Field One"].firstMatch
            XCTAssertTrue(station.wait(for: \.isHittable, toEqual: true, timeout: 45))
            station.tap()
            let browse = app.buttons["playback.browse"].firstMatch
            let inline = app.buttons["portrait.channel.Field One"].firstMatch
            let replay = liveTitle("First whistle", in: app)
            let back = app.buttons[german ? "Zurück zum Liveprogramm" : "Return to Live"].firstMatch
            // The sheet centres the current station. Replay actions sit above it.
            func revealActions() {
                let selected = app.buttons["switch.Field One"].firstMatch
                XCTAssertTrue(selected.waitForExistence(timeout: 8))
                if phone {
                    let start = selected.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.3))
                    start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 155)),
                        withVelocity: .slow, thenHoldForDuration: 0.25)
                }
            }
            let liveControl = phone ? app.buttons["playback.options"].firstMatch : browse
            XCTAssertTrue(liveControl.wait(for: \.isHittable, toEqual: true, timeout: 40))
            if phone {
                XCTAssertTrue(inline.wait(for: \.isSelected, toEqual: true, timeout: 10))
                XCTAssertFalse(browse.exists)
                liveControl.tap()
                let action = app.buttons["Catch Up"].firstMatch
                XCTAssertTrue(action.wait(for: \.isHittable, toEqual: true, timeout: 8))
                action.tap()
            } else {
                browse.tap()
            }
            revealActions()
            let catchUp = app.buttons[german ? "Nachholen" : "Catch Up"].firstMatch
            XCTAssertTrue(catchUp.wait(for: \.isHittable, toEqual: true, timeout: 8))
            XCTAssertFalse(back.exists)
            record("Catch Up on Field One")
            catchUp.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: 0.55)).tap()
            let earlier = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "First whistle")).firstMatch
            XCTAssertTrue(earlier.wait(for: \.isHittable, toEqual: true, timeout: 8))
            earlier.tap()
            XCTAssertTrue(replay.waitForExistence(timeout: 10))
            XCTAssertTrue(browse.wait(for: \.isHittable, toEqual: true, timeout: 40))
            XCTAssertFalse(inline.exists)
            record("Replay earlier programme")
            browse.tap()
            revealActions()
            XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 8))
            back.tap()
            XCTAssertTrue(replay.waitForNonExistence(timeout: 10))
            XCTAssertTrue(liveControl.wait(for: \.isHittable, toEqual: true, timeout: 40))
            XCTAssertTrue(liveTitle("Field One", in: app).exists)
            if phone { XCTAssertTrue(inline.isSelected) }
            record("Back to live")
            app.buttons["playback.close"].firstMatch.tap()
            XCTAssertTrue(station.wait(for: \.isSelected, toEqual: true, timeout: 8))
        }
    #endif

    func testChannelSurfing() async throws {
        let app = try launch(live: true, english: true)
        let field = app.buttons["channel.Field One"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 45))
        #if os(tvOS)
            let remote = XCUIRemote.shared
            for _ in 0..<4 where !field.hasFocus {
                remote.press(.right)
                if app.buttons["live.search"].firstMatch.hasFocus { remote.press(.down) }
            }
            XCTAssertTrue(field.hasFocus)
            remote.press(.select)
        #else
            field.tap()
        #endif
        let close = app.buttons["playback.close"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 40))
        #if os(tvOS)
            XCTAssertTrue(close.waitForNonExistence(timeout: 10))
            // AVKit may still have the timeline open after the buttons fade.
            let picture = app.descendants(matching: .any)["live.picture"].firstMatch
            XCTAssertTrue(picture.wait(for: \.hasFocus, toEqual: true, timeout: 8))
            remote.press(.down)
        #else
            // The close button is in the tree before the first picture fades in.
            let transport = app.buttons["playback.toggle"].firstMatch
            XCTAssertTrue(transport.waitForExistence(timeout: 10))
            XCTAssertTrue(transport.wait(for: \.isHittable, toEqual: true, timeout: 10))
            // Start away from Pause and the brightness and volume gestures.
            let picture = app.coordinate(withNormalizedOffset: CGVector(dx: 0.28, dy: 0.46))
            picture.press(forDuration: 0.1, thenDragTo: picture.withOffset(CGVector(dx: 2, dy: -95)))
        #endif
        XCTAssertTrue(liveTitle("Alpine", in: app).waitForExistence(timeout: 5))
        #if os(tvOS)
            remote.press(.down)
        #else
            app.buttons["Next channel"].firstMatch.tap()
        #endif
        XCTAssertTrue(liveTitle("City News", in: app).waitForExistence(timeout: 5))
        record("Station without listings")
        #if os(tvOS)
            remote.press(.up)
        #else
            picture.press(forDuration: 0.1, thenDragTo: picture.withOffset(CGVector(dx: 2, dy: 95)))
        #endif
        XCTAssertTrue(liveTitle("Alpine", in: app).waitForExistence(timeout: 5))
        #if os(tvOS)
            remote.press(.select)
            XCTAssertTrue(app.buttons["playback.browse"].firstMatch.wait(for: \.isEnabled, toEqual: true, timeout: 40))
        #else
            XCTAssertTrue(transport.wait(for: \.isHittable, toEqual: true, timeout: 40))
        #endif
        record("Reversed direction")
        #if os(tvOS)
            remote.press(.menu)
        #else
            close.tap()
        #endif
        let station = app.buttons["channel.Alpine"].firstMatch
        XCTAssertTrue(station.waitForExistence(timeout: 8))
        #if os(tvOS)
            XCTAssertTrue(station.wait(for: \.hasFocus, toEqual: true, timeout: 5))
        #else
            XCTAssertTrue(station.isSelected)
        #endif
    }

    func testLiveTV() async throws {
        let app = try launch(live: true, english: true)
        let field = app.buttons["channel.Field One"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        record("All channels")
        #if os(iOS)
            let favourite = app.buttons["Add Field One to favourites"].firstMatch
            XCTAssertTrue(favourite.waitForExistence(timeout: 5))
            favourite.tap()
            XCTAssertTrue(app.buttons["Remove Field One from favourites"].waitForExistence(timeout: 5))
            record("Guide")
            field.tap()
            let close = app.buttons["playback.close"]
            XCTAssertTrue(app.buttons["Next channel"].wait(for: \.isHittable, toEqual: true, timeout: 35))
            // The transport and the header can become interactive on different frames.
            XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 10))
            if UIDevice.current.userInterfaceIdiom == .phone {
                let toggle = app.buttons["playback.toggle"].firstMatch
                let first = app.buttons["portrait.channel.Field One"].firstMatch
                XCTAssertTrue(first.waitForExistence(timeout: 5))
                let title = liveTitle("Field One", in: app)
                XCTAssertTrue(title.waitForExistence(timeout: 5))
                XCTAssertLessThanOrEqual(close.frame.maxY, title.frame.minY)
                XCTAssertLessThan(toggle.frame.maxY, first.frame.minY)
                XCTAssertLessThan(app.buttons["Next channel"].firstMatch.frame.maxY, first.frame.minY)
                // In portrait, controls below the picture must outlive the landscape fade.
                try await Task.sleep(for: .seconds(6))
                XCTAssertTrue(toggle.isHittable && close.isHittable)
            }
            record("Playing live")
            app.buttons["Next channel"].tap()
            XCTAssertTrue(liveTitle("Alpine", in: app).waitForExistence(timeout: 12))
            let control = UIDevice.current.userInterfaceIdiom == .phone ? "portrait.groups" : "playback.browse"
            XCTAssertTrue(app.buttons[control].firstMatch.wait(for: \.isEnabled, toEqual: true, timeout: 35))
            XCTAssertTrue(app.buttons["Next channel"].wait(for: \.isHittable, toEqual: true, timeout: 35))
            record("Second live channel")
            XCTAssertLessThan(close.frame.midX, app.frame.width * 0.3)
            close.tap()
            let station = app.buttons["channel.Alpine"]
            XCTAssertTrue(station.wait(for: \.isHittable, toEqual: true, timeout: 8))
            XCTAssertTrue(station.isEnabled)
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
            for _ in 0..<4 where !field.hasFocus {
                remote.press(.right)
                if app.buttons["live.search"].firstMatch.hasFocus { remote.press(.down) }
            }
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
