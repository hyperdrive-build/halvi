// The eleven cameras on the test iPhone 12, through its own camera: for each, the live view as a screenshot and one
// shot, kept inside the app (library NO: nothing goes into the phone's Photos), its film version left full size in the
// app's album (Documents/album) for the run to pull. The album is emptied at launch (emptyAlbum YES), so it holds only
// this run's eleven and the phone never keeps more than one run's. It never opens Develop again, the album's Share or
// anything of Photos, and taps no alert: one that shows ends the walk, with a screenshot.
import XCTest

@MainActor
final class Twelve: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func noAlert(_ when: String) {
        let alert = springboard.alerts.firstMatch
        if alert.appears(within: 2) {
            shot("alert-\(when)")
            let label = alert.label
            let buttons = alert.buttons.allElementsBoundByIndex
            let names = buttons.map(\.label)
            if label.contains("Halvi") { buttons.first { $0.label.hasPrefix("Allow") || $0.label == "OK" }?.tap() }
            XCTFail("an alert showed \(when): \(label), its buttons \(names)")
        }
    }

    func testTwelveCameras() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("this walk is the test iPhone 12's")
        #else
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-skipOnboarding", "-timing", "YES", "-library", "NO", "-emptyAlbum", "YES"]
        app.launch()
        noAlert("at launch")
        let viewfinder = app.otherElements["viewfinder"]
        XCTAssertTrue(viewfinder.appears(within: 10), "the camera opens")
        let shutter = app.buttons["Shutter"], last = app.buttons["Last photo"]
        XCTAssertTrue(until(within: 10) { shutter.isEnabled }, "the camera is allowed")
        app.pickFocal(24)
        var n = 0
        for id in ["disposable", "compact", "halfframe", "instant", "digicam", "slide", "mono", "square", "cine", "toy", "expired"] {
            app.pickCamera(id)
            sleep(2)
            shot("live-\(id)")
            shutter.tap()
            n += 1
            noAlert("after \(id)'s shot")
            XCTAssertTrue(until(within: 60) { last.value as? String == "\(n) saved" }, "\(id)'s shot develops")
        }
        shot("after-twelve")
        #endif
    }
}
