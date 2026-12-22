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
            open("cloud.profile")
            XCTAssertTrue(app.buttons["cloud.confirm"].firstMatch.waitForExistence(timeout: 10))
            let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            capture.name = "Review"
            capture.lifetime = .keepAlways
            add(capture)
            #if os(tvOS)
                XCUIRemote.shared.press(.menu)
            #else
                open("cloud.cancel")
            #endif
            XCTAssertTrue(app.buttons["cloud.profile"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["cloud.stop"].firstMatch.exists)
        #else
            throw XCTSkip("Use a disposable simulator.")
        #endif
    }
}
