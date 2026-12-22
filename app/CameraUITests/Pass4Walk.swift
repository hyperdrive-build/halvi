// Pass 4 "Drunk-User" YC Walk & Adversarial Edge-Case Verification for Halvi:
// 1. Cold-launch 60s walk: 2-beat onboarding -> dial shift -> Open Camera -> live shoot ->
//    Album -> Roll -> Try Looks (LookStudio) -> Save -> Delete -> More menu -> Send Feedback (MoneyFeedbackSheet).
// 2. Adversarial denied-Photos recovery: shooting when Photos Add access is denied presents
//    "Photos access is off" with "Open Settings" + "Not now", while keeping the print
//    safely in Halvi's in-app album with ShareLink immediately available (zero lost work).
import XCTest

@MainActor
final class Pass4Walk: XCTestCase {
    private var scenePath: String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Scenes/park.jpg").path
    }

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func snap(_ name: String) {
        usleep(350_000)
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    func testDrunkUserAndAdversarialWalk() throws {
        // --- Part 1: 60s Cold-Launch Drunk-User Walk ---
        let app = XCUIApplication()
        app.launchArguments = ["-resetOnboarding", "-scene", scenePath, "-library", "NO", "-emptyAlbum", "YES"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()

        // Beat 1 -> turn dial to Cine -> Next -> Keep Cine -> Continue free -> Open Viewfinder
        let cine = app.buttons["onboarding stock cine"]
        XCTAssertTrue(cine.waitForExistence(timeout: 12), "Beat 1 dial visible")
        cine.tap()
        snap("01-beat1-dial")
        app.buttons["onboarding next"].tap()

        let keepStock = app.buttons["onboarding keep stock"]
        XCTAssertTrue(keepStock.waitForExistence(timeout: 8), "Beat 2 Keep Cine visible")
        keepStock.tap()

        let continueFree = app.buttons["onboarding continue free"]
        XCTAssertTrue(continueFree.waitForExistence(timeout: 8), "Beat 3 Paywall Continue free visible")
        continueFree.tap()

        // Beat 4 -> Open Viewfinder
        let openCam = app.buttons["onboarding open camera"]
        XCTAssertTrue(openCam.waitForExistence(timeout: 8), "Beat 4 Open Viewfinder visible")
        snap("02-beat4-prime")
        openCam.tap()

        // Continue free opens Point & Shoot -> shoot 1 photo
        let viewfinder = app.otherElements["viewfinder"]
        XCTAssertTrue(viewfinder.waitForExistence(timeout: 10), "Viewfinder opened")
        XCTAssertEqual(viewfinder.value as? String, "compact", "Continue free uses a free camera")
        let shutter = app.buttons["shutter"].exists ? app.buttons["shutter"] : app.buttons["Shutter"]
        let albumBtn = app.buttons["album"].exists ? app.buttons["album"] : app.buttons["Last photo"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 8), "Shutter button visible")
        shutter.tap()
        sleep(2)
        snap("03-shot-saved")

        // Open Album -> Roll -> Try Looks -> Save new look -> Delete one print
        XCTAssertTrue(albumBtn.waitForExistence(timeout: 10), "Album button visible")
        albumBtn.tap()
        let firstPhoto = app.buttons["album photo"].firstMatch
        XCTAssertTrue(firstPhoto.waitForExistence(timeout: 10), "Album opened with shot")
        firstPhoto.tap()
        let tryLooks = app.buttons["try looks"]
        XCTAssertTrue(tryLooks.waitForExistence(timeout: 8), "Roll opened")
        tryLooks.tap()

        let saveLook = app.buttons["save look"]
        XCTAssertTrue(saveLook.waitForExistence(timeout: 10), "Look Studio opened")
        snap("04-look-studio")
        let splitToggle = app.buttons["split compare toggle"]
        XCTAssertTrue(splitToggle.waitForExistence(timeout: 5), "Split compare toggle visible")
        splitToggle.tap()
        let tuneToggle = app.buttons["tune toggle"]
        XCTAssertTrue(tuneToggle.waitForExistence(timeout: 5), "Tune toggle visible")
        tuneToggle.tap()
        snap("04b-look-studio-split-tune")
        saveLook.tap()
        XCTAssertTrue(tryLooks.waitForExistence(timeout: 15), "Returned to Roll after Look Studio save")

        // Delete 1 photo from Roll
        app.buttons["Delete"].tap()
        let confirmDel = app.alerts.buttons["Delete"]
        XCTAssertTrue(confirmDel.waitForExistence(timeout: 5), "Delete confirmation shown")
        confirmDel.tap()
        XCTAssertTrue(app.buttons["close roll"].waitForExistence(timeout: 5), "Remaining print still shown after delete")
        app.buttons["close roll"].tap()
        XCTAssertTrue(app.buttons["album camera"].waitForExistence(timeout: 5), "Returned to Album")
        app.buttons["album camera"].tap()

        // Dismiss review sheet if accumulated multi-test delights triggered it
        if app.buttons["Not now"].waitForExistence(timeout: 1) {
            app.buttons["Not now"].tap()
        }
        // Open Camera Options menu -> Send Feedback -> verify MoneyFeedbackSheet renders cleanly
        let more = app.buttons["camera menu"].exists ? app.buttons["camera menu"] : app.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 8), "Camera menu visible")
        more.tap()
        let feedback: XCUIElement
        if app.buttons["Send Feedback"].waitForExistence(timeout: 3) {
            feedback = app.buttons["Send Feedback"]
        } else if app.buttons["Feedback & Support"].exists {
            feedback = app.buttons["Feedback & Support"]
        } else {
            feedback = app.buttons["send feedback"]
        }
        XCTAssertTrue(feedback.waitForExistence(timeout: 5), "Feedback row present in camera menu")
        feedback.tap()
        sleep(1)
        snap("05-feedback-sheet")
        app.terminate()

        // --- Part 2: Adversarial Denied-Photos Recovery (Zero Lost Work) ---
        let adv = XCUIApplication()
        adv.launchArguments = ["-skipOnboarding", "-scene", scenePath, "-denyPhotos", "YES", "-emptyAlbum", "YES"]
        XCUIDevice.shared.orientation = .portrait
        adv.launch()

        let advShutter = adv.buttons["shutter"].exists ? adv.buttons["shutter"] : adv.buttons["Shutter"]
        XCTAssertTrue(advShutter.waitForExistence(timeout: 12), "Adversarial viewfinder ready")
        advShutter.tap()

        // Alert must offer Open Settings + Not now
        let alert = adv.alerts["Photos access is off"]
        XCTAssertTrue(alert.waitForExistence(timeout: 10), "Denied Photos alert shown")
        XCTAssertTrue(alert.buttons["Open Settings"].exists, "Open Settings recovery button present")
        XCTAssertTrue(alert.buttons["Not now"].exists, "Not now escape button present")
        snap("06-denied-photos-alert")
        alert.buttons["Not now"].tap()

        // ZERO LOST WORK: print must still be saved in Halvi's album and shareable via ShareLink!
        sleep(2)
        let advAlbum = adv.buttons["album"].exists ? adv.buttons["album"] : adv.buttons["Last photo"]
        XCTAssertTrue(advAlbum.waitForExistence(timeout: 10), "Album button visible after denied save")
        advAlbum.tap()
        let keptPhoto = adv.buttons["album photo"].firstMatch
        XCTAssertTrue(keptPhoto.waitForExistence(timeout: 10), "Shot preserved in Halvi album despite Photos denied")
        keptPhoto.tap()
        let shareBtn = adv.buttons["Share"]
        XCTAssertTrue(shareBtn.waitForExistence(timeout: 8) && shareBtn.isHittable, "ShareLink recovery immediately available")
        snap("07-denied-recovery-shareable")

        // Verify Delete warns truthfully that photo is NOT in Photos library when denied
        adv.buttons["Delete"].tap()
        let delAlert = adv.alerts["Delete this photo from the album?"]
        XCTAssertTrue(delAlert.waitForExistence(timeout: 5), "Delete alert shown")
        XCTAssertTrue(delAlert.staticTexts["This photo isn't in your photo library and will be permanently removed."].exists,
                      "Delete alert warns about permanent removal when Photos denied")
        delAlert.buttons["Cancel"].tap()
    }
}
