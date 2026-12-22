// App Store & iPhone Duo raw screenshots for Halvi (run via apps-shared/store/shots.sh).
// Captures 5 varied, editorial, outcome-focused screens:
//   01-viewfinder : Full-bleed live viewfinder with Last Photo thumbnail + centered CameraStrip (Square 120, both sides filled)
//   02-gallery    : 2-column Visual Look Gallery with 6 unique real sample photos (no duplicated favourites)
//   03-onboarding : Beat 1 live tactile film-stock dial on Point & Shoot (warm golden daylight scene)
//   04-samples    : Cine Samples scrolled to vivid night neon photograph (matching "Cinematic after dark.")
//   05-album      : Single developed print in Roll with camera tag & Share / Try Looks / Favourite / Delete bar
// On iPhone Duo (GOMOKU_DUO=1), captures all 5 shots closed (-outer), folds open once, then captures all 5 (-inner).
import XCTest

@MainActor
final class Shots: XCTestCase {
    private let duo = ProcessInfo.processInfo.environment["GOMOKU_DUO"] != nil
    private var scenePath: String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Scenes/park.jpg").path
    }
    /// Distinct second real photograph for Shot 5 (Look Studio Split-Compare) so Shots 1 and 5 never reuse the same subject (Paul bwwykv/76viym).
    private var albumScenePath: String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Scenes/havana.jpg").path
    }

    override func setUp() async throws {
        continueAfterFailure = false
    }

    private func attach(_ name: String, _ screenshot: XCUIScreenshot) {
        let a = XCTAttachment(screenshot: screenshot)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func screenWithApp() -> XCUIScreenshot {
        let w = XCUIApplication().windows.firstMatch.frame.size
        let shots = XCUIScreen.screens.map { $0.screenshot() }
        let fits = shots.first { abs($0.image.size.width - w.width) < 2 && abs($0.image.size.height - w.height) < 2 }
        return fits ?? XCUIScreen.main.screenshot()
    }

    private func fold(_ position: String, _ orientation: String, until settled: @escaping (CGSize) -> Bool) {
        NSLog("simfold: %@ %@", position, orientation)
        let done = expectation(for: NSPredicate { _, _ in settled(XCUIApplication().windows.firstMatch.frame.size) }, evaluatedWith: nil)
        wait(for: [done], timeout: 60)
        sleep(2)
    }

    private func snap(_ name: String, suffix: String) {
        sleep(1)
        attach(name + suffix, duo ? screenWithApp() : XCUIScreen.main.screenshot())
    }

    private func launch(_ args: [String], orientation: UIDeviceOrientation, scene: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args + ["-scene", scene ?? scenePath, "-library", "NO"]
        XCUIDevice.shared.orientation = orientation
        app.launch()
        return app
    }

    private func walk(suffix: String, orientation: UIDeviceOrientation = .portrait) {
        // 1. Shoot 1 photo (distinct Havana street scene) -> Album -> Roll -> Look Studio Split-Compare + 3 Tune dials (05-album)
        let cam = launch(["-skipOnboarding", "-unlockPro", "-camera", "compact", "-fullScreen", "YES", "-stamp", "NO", "-emptyAlbum", "YES"], orientation: orientation, scene: albumScenePath)
        let shutter = cam.buttons["Shutter"]
        let last = cam.buttons["Last photo"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 12), "Shutter appeared (\(suffix))")
        shutter.tap()
        let saved = expectation(for: NSPredicate { _, _ in last.exists && (last.value as? String) == "1 saved" }, evaluatedWith: nil)
        wait(for: [saved], timeout: 20)
        last.tap()
        let firstPhoto = cam.buttons["album photo"].firstMatch
        XCTAssertTrue(firstPhoto.waitForExistence(timeout: 10), "Album opened (\(suffix))")
        firstPhoto.tap()
        let tryLooks = cam.buttons["try looks"]
        XCTAssertTrue(tryLooks.waitForExistence(timeout: 8), "Roll opened (\(suffix))")
        tryLooks.tap()
        let saveLook = cam.buttons["save look"]
        XCTAssertTrue(saveLook.waitForExistence(timeout: 10), "Look Studio opened (\(suffix))")
        if cam.buttons["split compare toggle"].waitForExistence(timeout: 4) {
            cam.buttons["split compare toggle"].tap()
            usleep(400_000)
        }
        if cam.buttons["tune toggle"].waitForExistence(timeout: 4) {
            cam.buttons["tune toggle"].tap()
            usleep(400_000)
        }
        snap("05-album", suffix: suffix)
        cam.terminate()

        // 2. Full-bleed live viewfinder in clean shooting mode on Point & Shoot (01-viewfinder)
        let vf = launch(["-skipOnboarding", "-unlockPro", "-camera", "compact", "-fullScreen", "YES", "-stamp", "NO"], orientation: orientation)
        XCTAssertTrue(vf.buttons["Shutter"].waitForExistence(timeout: 12), "Viewfinder opened (\(suffix))")
        snap("01-viewfinder", suffix: suffix)
        vf.terminate()

        // 3. Darkroom Onboarding Beat 1 live tactile film-stock dial (03-onboarding)
        let onb = launch(["-resetOnboarding", "-unlockPro"], orientation: orientation)
        XCTAssertTrue(onb.buttons.firstMatch.waitForExistence(timeout: 12), "Onboarding opened (\(suffix))")
        usleep(900_000)
        snap("03-onboarding", suffix: suffix)
        onb.terminate()

        // 4. 2-column Visual Look Gallery with distinct curated sample photographs (02-gallery)
        let gal = launch(["-skipOnboarding", "-unlockPro", "-camera", "compact", "-shotFavourites", "", "-shotPage", "list"], orientation: orientation)
        XCTAssertTrue(gal.buttons["star-compact"].waitForExistence(timeout: 12), "Look gallery opened (\(suffix))")
        snap("02-gallery", suffix: suffix)
        gal.terminate()

        // 5. Full-screen Cine sample photographs showcasing night crimson halation (04-samples)
        let smp = launch(["-skipOnboarding", "-unlockPro", "-camera", "cine", "-shotPage", "samples"], orientation: orientation)
        XCTAssertTrue(smp.buttons["Try"].waitForExistence(timeout: 12), "Samples opened (\(suffix))")
        smp.swipeUp()
        usleep(400_000)
        smp.swipeUp()
        usleep(400_000)
        snap("04-samples", suffix: suffix)
        smp.terminate()
    }

    func testShots() throws {
        guard duo else {
            walk(suffix: "")
            return
        }
        walk(suffix: "-outer", orientation: .portrait)
        let host = launch(["-skipOnboarding"], orientation: .portrait)
        fold("open", "landscapeLeft") { $0.height > $0.width && $0.width > 600 }
        host.terminate()
        walk(suffix: "-inner", orientation: .landscapeLeft)
        let restore = launch(["-skipOnboarding"], orientation: .landscapeLeft)
        fold("closed", "portrait") { $0.width < 600 }
        restore.terminate()
    }
}
