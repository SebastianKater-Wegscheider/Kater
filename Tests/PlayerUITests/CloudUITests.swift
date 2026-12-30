import XCTest

@MainActor
final class CloudUITests: XCTestCase {
    func testReviewAndCancel() throws {
        #if targetEnvironment(simulator)
            continueAfterFailure = false
            let app = XCUIApplication()
            #if os(tvOS)
                let languages = ["-AppleLanguages", "(de)", "-language.interface", "en"]
            #else
                let languages = ["-AppleLanguages", "(en)", "-language.interface", "de"]
            #endif
            app.launchArguments = ["--cloud-review", "-setup.hasConnectedSource", "NO", "-playback.audio", "en"] + languages
            app.launch()
            func revealProfile() {
                #if os(iOS)
                    // A long introduction can put the first lazy row below the visible form.
                    let profile = app.buttons["cloud.profile"].firstMatch
                    if !profile.waitForExistence(timeout: 2) { app.swipeUp() }
                #endif
            }
            func open(_ id: String) {
                let button = app.buttons[id].firstMatch
                XCTAssertTrue(button.waitForExistence(timeout: 25), id)
                #if os(tvOS)
                    let remote = XCUIRemote.shared
                    if id == "welcome.icloud" {
                        for _ in 0..<9 {
                            if button.hasFocus { break }
                            remote.press(.down)
                        }
                        XCTAssertTrue(button.hasFocus, id)
                    }
                    // Select the safe default on each new screen. The next
                    // destination verifies focus, including List-backed rows.
                    remote.press(.select)
                #else
                    button.tap()
                #endif
            }
            open("welcome.icloud")
            open("cloud.check")
            revealProfile()
            open("cloud.profile")
            let confirm = app.buttons["cloud.confirm"].firstMatch
            let cancel = app.buttons["cloud.cancel"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(timeout: 10))
            XCTAssertFalse(confirm.label.isEmpty)
            XCTAssertFalse(cancel.label.isEmpty)
            #if os(tvOS)
                XCTAssertTrue(confirm.wait(for: \.hasFocus, toEqual: true, timeout: 6))
                XCUIRemote.shared.press(.down)
                XCTAssertTrue(cancel.wait(for: \.hasFocus, toEqual: true, timeout: 6))
                XCUIRemote.shared.press(.up)
                XCTAssertTrue(confirm.wait(for: \.hasFocus, toEqual: true, timeout: 6))
            #else
                XCTAssertTrue(confirm.isHittable)
                XCTAssertTrue(cancel.isHittable)
            #endif
            let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            capture.name = "Review"
            capture.lifetime = .keepAlways
            add(capture)
            #if os(iOS)
                let local = app.buttons["Dieses Gerät · Englisch"].firstMatch
                let incoming = app.buttons["Mac · Deutsch"].firstMatch
                func revealAudio() {
                    for _ in 0..<4 {
                        if local.isHittable && incoming.isHittable { break }
                        app.collectionViews.firstMatch.swipeUp()
                    }
                    XCTAssertTrue(local.isHittable)
                    XCTAssertTrue(incoming.isHittable)
                }
                func expectUploads(_ count: Int) {
                    let summary = app.staticTexts["Änderungen zum Hochladen: \(count)"]
                    XCTAssertTrue(summary.waitForExistence(timeout: 5))
                }

                revealAudio()
                expectUploads(0)
                local.tap()
                expectUploads(1)
                incoming.tap()
                expectUploads(0)
                local.tap()
                expectUploads(1)
                open("cloud.cancel")
                revealProfile()
                open("cloud.profile")
                XCTAssertTrue(confirm.waitForExistence(timeout: 5))
                revealAudio()
                expectUploads(0)
            #endif
            #if os(tvOS)
                XCUIRemote.shared.press(.menu)
            #else
                open("cloud.cancel")
                revealProfile()
            #endif
            XCTAssertTrue(app.buttons["cloud.profile"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["cloud.stop"].firstMatch.exists)
        #else
            throw XCTSkip("Use a disposable simulator.")
        #endif
    }
}
