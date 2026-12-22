// The first photo after a launch, once through each of the eleven cameras, on the test iPhone 12: launch, pick the
// camera, shoot, wait for it to develop, quit, again. The app was ended for memory on a first develop (Nov 15 21:03);
// each develop's steps and the app's memory are in Documents/timing.txt. Library NO: nothing goes into Photos. It taps
// no alert: one that shows ends the walk.
import XCTest

@MainActor
final class FirstShot: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    func testFirstShotAfterLaunch() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("this walk is the test iPhone 12's")
        #else
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-skipOnboarding", "-timing", "YES", "-library", "NO", "-emptyAlbum", "YES"]
        for id in ["disposable", "compact", "halfframe", "instant", "digicam", "slide", "mono", "square", "cine", "toy", "expired"] {
            app.launch()
            let alert = springboard.alerts.firstMatch
            XCTAssertFalse(alert.appears(within: 2), "an alert showed at \(id)'s launch, left untouched")
            let shutter = app.buttons["Shutter"], last = app.buttons["Last photo"]
            XCTAssertTrue(until(within: 10) { shutter.isEnabled }, "the camera is allowed at \(id)'s launch")
            app.pickCamera(id)
            sleep(2)
            shutter.tap()
            XCTAssertFalse(alert.appears(within: 1), "an alert showed after \(id)'s shot, left untouched")
            XCTAssertTrue(until(within: 60) { last.value as? String == "1 saved" }, "\(id)'s first shot develops")
            app.terminate()
        }
        #endif
    }
}
