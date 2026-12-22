// Product Common-Sense Pass (ask wcf45e) — captures every entry point and mid-flow
// interactive state on narrow 375pt iPhone SE for blind first-time-user visual critique.
import XCTest

@MainActor
final class ProductAuditWalk: XCTestCase {
    private var scenePath: String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Scenes/park.jpg").path
    }

    private var outDir: String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // CameraUITests
            .deletingLastPathComponent() // app
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("seen/audit-ios").path
    }

    override func setUp() async throws {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
    }

    private func snap(_ name: String) {
        usleep(450_000)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        try? data.write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
    }

    func testWalkAllMidFlowStates() {
        let app = XCUIApplication()
        app.launchArguments = ["-resetOnboarding", "-scene", scenePath, "-library", "NO", "-emptyAlbum", "YES"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()

        // 1-4. Onboarding Beats 1 -> 4
        XCTAssertTrue(app.buttons["onboarding stock cine"].waitForExistence(timeout: 12))
        app.buttons["onboarding stock cine"].tap()
        snap("01-onb-beat1")
        app.buttons["onboarding next"].tap()
        XCTAssertTrue(app.buttons["onboarding keep stock"].waitForExistence(timeout: 8))
        app.buttons["onboarding keep stock"].tap()
        XCTAssertTrue(app.buttons["onboarding continue free"].waitForExistence(timeout: 8))
        app.buttons["onboarding continue free"].tap()
        XCTAssertTrue(app.buttons["onboarding open camera"].waitForExistence(timeout: 8))
        snap("02-onb-beat4")
        app.buttons["onboarding open camera"].tap()

        // 3. Viewfinder resting
        XCTAssertTrue(app.otherElements["viewfinder"].waitForExistence(timeout: 10))
        snap("03-viewfinder-rest")

        app.buttons["Camera tools"].tap()
        // 4. Exposure ruler open
        if app.buttons["Exposure"].waitForExistence(timeout: 4) {
            app.buttons["Exposure"].tap()
            snap("04-viewfinder-exposure")
            app.buttons["Exposure"].tap()
        }

        // 5. Colour temperature ruler open
        if app.buttons["Color temperature"].waitForExistence(timeout: 4) {
            app.buttons["Color temperature"].tap()
            snap("05-viewfinder-temp")
            app.buttons["Color temperature"].tap()
        }

        // 6. Focal length selector open
        if app.buttons["Focal length"].waitForExistence(timeout: 4) {
            app.buttons["Focal length"].tap()
            snap("06-viewfinder-focal")
            app.buttons["Focal length"].tap()
        }

        // 7. Timer selector open
        if app.buttons["Timer"].waitForExistence(timeout: 4) && app.buttons["Timer"].isHittable {
            app.buttons["Timer"].tap()
            snap("07-viewfinder-timer")
            if app.buttons["No timer"].waitForExistence(timeout: 3) {
                app.buttons["No timer"].tap()
                usleep(300_000)
            }
        }

        // 8. More menu open
        if app.buttons["More"].waitForExistence(timeout: 4) && app.buttons["More"].isHittable {
            app.buttons["More"].tap()
            snap("08-viewfinder-more-menu")
            // Dismiss menu by tapping window center
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            usleep(400_000)
        }

        // 9. Camera settings sheet open (on Cine — no date back!)
        if app.buttons["Camera settings"].waitForExistence(timeout: 4) && app.buttons["Camera settings"].isHittable {
            app.buttons["Camera settings"].tap()
            usleep(500_000)
            snap("09-camera-settings-cine")
            // Tap dimmed scrim at top to dismiss half-sheet cleanly
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
            usleep(500_000)
        }

        // 10. Camera strip + Samples triptych modal + All 11 Cameras gallery
        if app.buttons["look pill"].waitForExistence(timeout: 5) && app.buttons["look pill"].isHittable {
            app.buttons["look pill"].tap()
            usleep(450_000)
            snap("10-camera-strip")

            if app.buttons["Samples"].waitForExistence(timeout: 4) && app.buttons["Samples"].isHittable {
                app.buttons["Samples"].tap()
                usleep(500_000)
                snap("11-samples-modal")
                if app.buttons["Close samples"].waitForExistence(timeout: 4) {
                    app.buttons["Close samples"].tap()
                    usleep(400_000)
                }
            }

            if app.buttons["List"].waitForExistence(timeout: 4) && app.buttons["List"].isHittable {
                app.buttons["List"].tap()
                usleep(500_000)
                snap("12-camera-gallery-top")
                app.swipeUp()
                usleep(450_000)
                snap("13-camera-gallery-scrolled")
                if app.buttons["card-compact"].exists && app.buttons["card-compact"].isHittable {
                    app.buttons["card-compact"].tap()
                } else {
                    app.swipeDown()
                    usleep(350_000)
                    if app.buttons["card-compact"].exists { app.buttons["card-compact"].tap() }
                }
                usleep(450_000)
            }
        }

        // 13b. Camera settings sheet on Point & Shoot '95 (HAS date back + effects!)
        if app.buttons["Camera settings"].waitForExistence(timeout: 4) && app.buttons["Camera settings"].isHittable {
            app.buttons["Camera settings"].tap()
            usleep(500_000)
            snap("13b-camera-settings-compact")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
            usleep(500_000)
        }
    }

    func testWalkAlbumRollAndLookStudio() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-scene", scenePath, "-library", "NO", "-emptyAlbum", "YES"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()

        let shutter = app.buttons["Shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 12))
        for _ in 0..<3 {
            shutter.tap()
            usleep(1_400_000)
            // Dismiss any review sheet/popup if triggered mid-session
            if app.buttons["Not Now"].waitForExistence(timeout: 0.5) { app.buttons["Not Now"].tap() }
            if app.buttons["Close"].waitForExistence(timeout: 0.5) { app.buttons["Close"].tap() }
        }
        usleep(600_000)
        if app.buttons["Not Now"].exists { app.buttons["Not Now"].tap() }
        if app.buttons["xmark"].exists { app.buttons["xmark"].tap() }
        // Tap top-right X on custom review sheet if present
        if app.buttons["Write a review"].exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.08)).tap()
            usleep(400_000)
        }

        // 14. Album with 3 shots
        let albumBtn = app.buttons["Last photo"]
        XCTAssertTrue(albumBtn.waitForExistence(timeout: 8))
        albumBtn.tap()
        XCTAssertTrue(app.buttons["album photo"].firstMatch.waitForExistence(timeout: 8))
        snap("14-album-3shots")

        // 15. Album Filter menu open
        if app.buttons["album filter"].waitForExistence(timeout: 4) && app.buttons["album filter"].isHittable {
            app.buttons["album filter"].tap()
            snap("15-album-filter-menu")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            usleep(400_000)
        }

        // 16. Album Multi-Select mode with 2 photos checked (Paul's Pyur scenario!)
        if app.buttons["Select"].waitForExistence(timeout: 4) && app.buttons["Select"].isHittable {
            app.buttons["Select"].tap()
            usleep(350_000)
            let photos = app.buttons.matching(identifier: "album photo")
            if photos.count >= 2 {
                photos.element(boundBy: 0).tap()
                usleep(250_000)
                photos.element(boundBy: 1).tap()
                usleep(350_000)
            }
            snap("16-album-select-2photos")
            if app.buttons["end selecting"].waitForExistence(timeout: 4) {
                app.buttons["end selecting"].tap()
                usleep(350_000)
            }
        }

        // 17. Roll single-photo view
        app.buttons["album photo"].firstMatch.tap()
        XCTAssertTrue(app.buttons["try looks"].waitForExistence(timeout: 8))
        snap("17-roll-single")

        // 18. Roll Delete confirmation alert
        if app.buttons["Delete"].waitForExistence(timeout: 4) && app.buttons["Delete"].isHittable {
            app.buttons["Delete"].tap()
            usleep(400_000)
            snap("18-roll-delete-alert")
            if app.alerts.buttons["Cancel"].exists {
                app.alerts.buttons["Cancel"].tap()
                usleep(350_000)
            }
        }

        // 19-20. Look Studio default + Split Compare + Tune Sliders + Date/Flaws toggles
        app.buttons["try looks"].tap()
        XCTAssertTrue(app.buttons["save look"].waitForExistence(timeout: 10))
        snap("19-look-studio-default")

        if app.buttons["split compare toggle"].waitForExistence(timeout: 4) {
            app.buttons["split compare toggle"].tap()
        }
        if app.buttons["tune toggle"].waitForExistence(timeout: 4) {
            app.buttons["tune toggle"].tap()
        }
        if app.buttons["studio date toggle"].exists {
            app.buttons["studio date toggle"].tap()
        }
        usleep(450_000)
        snap("20-look-studio-split-tune")

        // Close Look Studio -> return to Roll -> close Roll -> back to Camera -> Feedback Sheet
        if app.buttons["close look studio"].exists {
            app.buttons["close look studio"].tap()
            usleep(450_000)
        }
        if app.buttons["close roll"].exists {
            app.buttons["close roll"].tap()
            usleep(450_000)
        }
        if app.buttons["album camera"].exists {
            app.buttons["album camera"].tap()
            usleep(450_000)
        }
        if app.buttons["More"].waitForExistence(timeout: 5) && app.buttons["More"].isHittable {
            app.buttons["More"].tap()
            usleep(350_000)
            let fb = app.buttons["Send Feedback"].exists ? app.buttons["Send Feedback"] : app.buttons["send feedback"]
            if fb.waitForExistence(timeout: 4) {
                fb.tap()
                usleep(500_000)
                snap("21-feedback-sheet")
            }
        }
    }
}
