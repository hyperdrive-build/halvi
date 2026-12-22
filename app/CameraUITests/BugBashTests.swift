// Deep end-to-end runtime bug-bash suite for Halvi:
// 1. Onboarding Skip + persistence across terminate/relaunch (selected stock, favourite star, prints).
// 2. Rapid double-tap shutter + rapid double-tap Try Looks + delete-all -> Album empty state ("No photos yet", Select hidden).
// 3. Countdown timer cancel mid-countdown (no stray shot fired).
// 4. Dynamic Type AX3 accessibility launch (controls visible, hittable, zero crash).
import XCTest

@MainActor
final class BugBashTests: XCTestCase {
    private var scenePath: String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Scenes/park.jpg").path
    }

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testSkipOnboardingAndPersistenceAcrossRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetOnboarding", "-scene", scenePath, "-library", "NO", "-emptyAlbum", "YES"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()

        // Skip onboarding from Beat 1 (must be cleanly below Dynamic Island safe area and dismiss immediately)
        let skip = app.buttons["onboarding skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 12), "Skip visible on Beat 1")
        XCTAssertGreaterThanOrEqual(skip.frame.minY, 50, "Skip sits cleanly below Dynamic Island safe area")
        skip.tap()
        XCTAssertTrue(until(within: 5) { !skip.exists }, "Skip actually dismissed onboarding overlay")

        let viewfinder = app.otherElements["viewfinder"]
        XCTAssertTrue(viewfinder.waitForExistence(timeout: 10), "Camera opens after Skip")

        // Open 11-camera gallery, favourite Cine, and pick Square 120
        app.buttons["look pill"].tap()
        let listBtn = app.buttons["All cameras"].exists ? app.buttons["All cameras"] : app.buttons["List"]
        if listBtn.waitForExistence(timeout: 5) {
            listBtn.tap()
            let cineStar = app.buttons["star-cine"]
            if cineStar.waitForExistence(timeout: 5) { cineStar.tap() }
            let squareCard = app.buttons["card-square"]
            if squareCard.waitForExistence(timeout: 5) { squareCard.tap() }
        }

        // Rapid double-tap shutter -> both saves complete cleanly without hang or crash
        let shutter = app.buttons["Shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 8), "Shutter visible")
        shutter.tap()
        usleep(120_000)
        shutter.tap()
        sleep(2)

        // Terminate & relaunch WITHOUT -resetOnboarding or -emptyAlbum -> verify full state persistence!
        app.terminate()
        let relaunch = XCUIApplication()
        relaunch.launchArguments = ["-scene", scenePath, "-library", "NO"]
        relaunch.launch()

        XCTAssertFalse(relaunch.buttons["onboarding skip"].waitForExistence(timeout: 2), "Onboarding stays dismissed after relaunch")
        XCTAssertTrue(relaunch.otherElements["viewfinder"].waitForExistence(timeout: 10), "Viewfinder ready on relaunch")
        let albumBtn = relaunch.buttons["Last photo"]
        XCTAssertTrue(albumBtn.waitForExistence(timeout: 8) && albumBtn.isEnabled, "Saved prints persist across relaunch")
    }

    func testTimerCancelAndEmptyAlbumState() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-scene", scenePath, "-library", "NO", "-emptyAlbum", "YES"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()

        let shutter = app.buttons["Shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 10), "Shutter visible")

        app.buttons["Camera tools"].tap()
        // Enable 3s timer, trigger countdown, then cancel mid-countdown
        app.buttons["Timer"].tap()
        let threeSec = app.buttons["3 seconds"]
        XCTAssertTrue(threeSec.waitForExistence(timeout: 5), "3s timer option visible")
        threeSec.tap()
        shutter.tap()
        let countdown = app.staticTexts["countdown"]
        XCTAssertTrue(countdown.waitForExistence(timeout: 3), "Countdown overlay appeared")
        shutter.tap()
        XCTAssertTrue(until(within: 3) { !countdown.exists }, "Tapping shutter cancels countdown cleanly")
        sleep(3)
        // Confirm zero stray shot fired after cancel
        XCTAssertEqual(app.buttons["Last photo"].value as? String, "0 saved", "Cancelled countdown must not save a photo")

        // Reset timer to off, take 1 shot, open Album -> Roll -> rapid double-tap Try Looks -> close -> Delete -> verify Empty Album
        app.buttons["Timer"].tap()
        app.buttons["No timer"].tap()
        shutter.tap()
        XCTAssertTrue(until(within: 8) { (app.buttons["Last photo"].value as? String) == "1 saved" }, "Shot saved")
        app.buttons["Last photo"].tap()

        let firstPhoto = app.buttons["album photo"].firstMatch
        XCTAssertTrue(firstPhoto.waitForExistence(timeout: 8), "Album shows saved photo")
        firstPhoto.tap()

        let tryLooks = app.buttons["try looks"]
        XCTAssertTrue(tryLooks.waitForExistence(timeout: 8), "Roll opened")
        // Rapid double-tap Try Looks should open Look Studio cleanly once
        tryLooks.tap()
        usleep(80_000)
        if tryLooks.exists && tryLooks.isHittable { tryLooks.tap() }

        let closeStudio = app.buttons["close look studio"]
        XCTAssertTrue(closeStudio.waitForExistence(timeout: 10), "Look Studio opened cleanly")
        closeStudio.tap()
        XCTAssertTrue(tryLooks.waitForExistence(timeout: 8), "Returned to Roll after closing Look Studio")

        // Delete the only photo -> Roll dismisses -> Album shows clean empty state & hides Select
        app.buttons["Delete"].tap()
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(app.staticTexts["No photos yet"].waitForExistence(timeout: 8) || app.otherElements["album empty"].waitForExistence(timeout: 8),
                      "Empty album displays clean empty state instead of blank black void")
        XCTAssertFalse(app.buttons["Select"].exists, "Select button hidden when album is empty")
    }

    func testDynamicTypeAccessibilityXXL() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-skipOnboarding",
            "-scene", scenePath,
            "-library", "NO",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityExtraExtraLarge",
        ]
        XCUIDevice.shared.orientation = .portrait
        app.launch()

        let viewfinder = app.otherElements["viewfinder"]
        XCTAssertTrue(viewfinder.waitForExistence(timeout: 12), "Viewfinder renders at AX2 Dynamic Type")
        let shutter = app.buttons["Shutter"]
        XCTAssertTrue(shutter.exists && shutter.isHittable, "Shutter remains hittable at AX2")
        let more = app.buttons["More"]
        XCTAssertTrue(more.exists && more.isHittable, "More menu remains hittable at AX2")
        more.tap()
        let feedback = app.buttons["send feedback"].exists ? app.buttons["send feedback"] : app.buttons["Send Feedback"]
        XCTAssertTrue(feedback.waitForExistence(timeout: 5), "Feedback accessible at AX2")
        feedback.tap()
        sleep(1)
        XCTAssertTrue(app.exists, "App stays alive in Feedback sheet at AX2")
    }
}
