// SPDX-License-Identifier: MPL-2.0
import XCTest

#if os(iOS) && targetEnvironment(simulator)
    extension PlayerUITests {
        private func recordSearch(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }

        private func checkMinute(_ row: XCUIElement, in field: XCUIElement) {
            XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 8))
            recordSearch("Before guide refresh")
            // Browse samples the clock every 30 seconds. Two samples cross
            // a minute boundary regardless of when the search began.
            let disappeared = row.waitForNonExistence(timeout: 65)
            recordSearch("After guide refresh")
            XCTAssertFalse(disappeared, "The guide refresh removed a later search result.")
            XCTAssertTrue(row.isHittable, "The guide refresh moved the result out of view.")
            XCTAssertEqual(field.value as? String, "Field")
        }

        func testLiveSearchAcrossGuideMinute() {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = ["--lineup-fixture", "--live-tab", "-AppleLanguages", "(de)", "-language.interface", "en"]
            app.launch()
            let first = app.buttons["channel.Field 1 HD"].firstMatch
            XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 90))
            let toggle = app.buttons["live.search"].firstMatch
            toggle.tap()
            let field = app.textFields["live.query"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 8))
            // Scope the result to the 40 distinct stations in the first group.
            app.buttons["This group"].firstMatch.tap()
            field.tap()
            field.typeText("Field\n")
            XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 10))
            let last = app.buttons["channel.Field 40 HD"].firstMatch
            for _ in 0..<18 {
                if last.exists && last.isHittable { break }
                app.swipeUp()
            }
            checkMinute(last, in: field)
            // A deliberate scope change must still start at the first match.
            app.buttons["All channels"].firstMatch.tap()
            XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertEqual(field.value as? String, "Field")
            toggle.tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 8))
            XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 8))
            recordSearch("Back to the original group")

            // A search started near the end must also return there.
            for _ in 0..<18 {
                if last.exists && last.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(last.wait(for: \.isHittable, toEqual: true, timeout: 8))
            toggle.tap()
            XCTAssertTrue(field.waitForExistence(timeout: 8))
            field.tap()
            field.typeText("Field 1 HD\n")
            XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 10))
            toggle.tap()
            XCTAssertTrue(field.waitForNonExistence(timeout: 8))
            XCTAssertTrue(last.wait(for: \.isHittable, toEqual: true, timeout: 8))
            recordSearch("Back to later station")
        }

        func testScheduleSearchAcrossGuideMinute() {
            continueAfterFailure = false
            let app = XCUIApplication()
            let german = UIDevice.current.userInterfaceIdiom == .pad
            app.launchArguments = [
                "--lineup-fixture", "--live-tab", "-AppleLanguages", german ? "(en)" : "(de)",
                "-language.interface", german ? "de" : "en",
            ]
            app.launch()
            let first = app.buttons["channel.Field 1 HD"].firstMatch
            XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 90))
            app.buttons["guide.open"].firstMatch.tap()
            let search = app.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 12))
            search.tap()
            search.typeText("Field\n")
            let row = app.staticTexts["Field 3 4K"].firstMatch
            for _ in 0..<18 {
                if row.exists && row.isHittable { break }
                app.swipeUp(velocity: .slow)
            }
            checkMinute(row, in: search)
            // A narrower query should show the station and its Watch action,
            // even if the remaining programme list is several screens tall.
            search.tap()
            search.typeText(" 2 HD\n")
            XCTAssertTrue(app.staticTexts["Field 2 HD"].firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertTrue(row.waitForNonExistence(timeout: 8))
            recordSearch("Guide query changed")
            app.buttons["guide.close"].firstMatch.tap()
            XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 10))
        }

        func testExpandedSearchAcrossGuideMinute() {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = ["--lineup-fixture", "-AppleLanguages", "(en)", "-language.interface", "de"]
            app.launch()
            let search = app.buttons["Suche"].firstMatch
            XCTAssertTrue(search.wait(for: \.isHittable, toEqual: true, timeout: 90))
            search.tap()
            let field = app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 10))
            field.tap()
            field.typeText("Field\n")
            let first = app.buttons["channel.Field 1 HD"].firstMatch
            XCTAssertTrue(first.waitForExistence(timeout: 15))
            // The lineup has 60 groups of 40 Field stations. No Field 31
            // can be present in the initial slice of 30 search results.
            let more = app.buttons["Mehr anzeigen"].firstMatch
            for _ in 0..<18 {
                if more.exists && more.isHittable { break }
                app.swipeUp()
            }
            XCTAssertTrue(more.wait(for: \.isHittable, toEqual: true, timeout: 8))
            let next = app.buttons["channel.Field 31 HD"].firstMatch
            XCTAssertFalse(next.exists)
            more.tap()
            if !next.isHittable {
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.7))
                let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4))
                from.press(forDuration: 0.1, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
            }
            checkMinute(next, in: field)
        }
    }
#endif
