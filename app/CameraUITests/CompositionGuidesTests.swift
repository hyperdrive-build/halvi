import XCTest

final class CompositionGuidesTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testCompositionGuidesEndToEnd() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-unlockPro"]
        app.launch()

        let viewfinder = app.otherElements["viewfinder"]
        XCTAssertTrue(viewfinder.waitForExistence(timeout: 12), "Viewfinder must appear")

        app.buttons["Camera tools"].tap()
        // 1. Open Composition Guides drawer from tool bar
        let guidesToggle = app.buttons["composition guides toggle"]
        XCTAssertTrue(guidesToggle.waitForExistence(timeout: 6), "Composition Guides button must exist")
        guidesToggle.tap()

        // 2. Select Portrait Full guide (Free) -> verify live overlay + Ghost Bar + info/favorite buttons appear
        let portraitCard = app.buttons["guide-portrait-full"]
        XCTAssertTrue(portraitCard.waitForExistence(timeout: 5), "Portrait guide card must appear")
        portraitCard.tap()

        let overlay = app.otherElements["composition overlay"]
        XCTAssertTrue(overlay.waitForExistence(timeout: 5), "Composition overlay must appear on viewfinder")

        // 3. Toggle Ghost Example 1 and adjust opacity
        let ghost1 = app.buttons["ghost example 1"]
        XCTAssertTrue(ghost1.waitForExistence(timeout: 4), "Ghost example 1 button must appear")
        ghost1.tap()

        let favBtn = app.buttons["guide favourite button"]
        XCTAssertTrue(favBtn.waitForExistence(timeout: 4), "Favourite guide button must appear")
        favBtn.tap()

        // 4. Open (i) 4-step Composition Guide lesson sheet and dismiss
        let infoBtn = app.buttons["guide info button"]
        XCTAssertTrue(infoBtn.waitForExistence(timeout: 4), "Guide info button must appear")
        infoBtn.tap()

        XCTAssertTrue(app.staticTexts["COMPOSITION GUIDE"].waitForExistence(timeout: 5), "Lesson sheet eyebrow must appear")
        XCTAssertTrue(app.staticTexts["Camera Height"].exists, "Step 1 Camera Height must appear")

        let closeInfo = app.buttons["close guide info"]
        XCTAssertTrue(closeInfo.waitForExistence(timeout: 4))
        closeInfo.tap()
        XCTAssertTrue(viewfinder.waitForExistence(timeout: 5))

        // 5. Turn guide off -> overlay disappears
        let offBtn = app.buttons["guide-off"]
        XCTAssertTrue(offBtn.waitForExistence(timeout: 5))
        offBtn.tap()
        XCTAssertFalse(overlay.waitForExistence(timeout: 2), "Overlay must clear when Off is tapped")
    }
}
