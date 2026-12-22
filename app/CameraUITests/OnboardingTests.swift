import XCTest

@MainActor
final class OnboardingTests: XCTestCase {
    private let app = XCUIApplication()

    private func shot(_ name: String) {
        let img = XCUIScreen.main.screenshot()
        let a = XCTAttachment(screenshot: img)
        a.name = name
        a.lifetime = .keepAlways
        add(a)
        if let dir = ProcessInfo.processInfo.environment["SHOT_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir).appendingPathComponent("\(name).jpg")
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            if let data = img.image.jpegData(compressionQuality: 0.90) {
                try? data.write(to: url)
            }
        }
    }

    func testOnboardingBeats() {
        continueAfterFailure = false
        app.launchArguments = ["-resetOnboarding", "-previewStore", "-scene", URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Scenes/park.jpg").path]
        app.launch()

        // Beat 1: live tactile film stock dial + 58pt Next CTA + >=44pt Skip
        let next = app.buttons["onboarding next"]
        XCTAssertTrue(next.appears(within: 12), "Beat 1 opens with Next CTA")
        usleep(750_000)
        XCTAssertGreaterThanOrEqual(next.frame.height, 54, "Next CTA is >=54pt tall")
        let skip = app.buttons["onboarding skip"]
        XCTAssertTrue(skip.exists && skip.frame.height >= 44, "Skip button is >=44pt")
        let screen = app.windows.firstMatch.frame
        XCTAssertLessThanOrEqual(next.frame.maxY, screen.maxY, "Beat 1 CTA fits on screen without clipping")
        shot("01-beat1-initial")

        // Step through 120 then Cine on the centered tactile dial and verify live preview + centered alignment
        let square = app.buttons["onboarding stock square"]
        XCTAssertTrue(square.exists && square.frame.height >= 44, "120 dial notch is >=44pt")
        square.tap()
        let preview = app.otherElements["onboarding preview"]
        XCTAssertTrue(until(within: 3) { preview.label.contains("Square") }, "Tapping 120 shifts the live sample frame")
        usleep(450_000)

        let cine = app.buttons["onboarding stock cine"]
        XCTAssertTrue(cine.exists && cine.frame.height >= 44, "Cine dial notch is >=44pt")
        cine.tap()
        XCTAssertTrue(until(within: 3) { preview.label.contains("Cine") }, "Tapping Cine shifts the live sample frame")
        usleep(700_000)
        let dial = app.otherElements["onboarding dial"]
        XCTAssertLessThan(abs(cine.frame.midX - dial.frame.midX), 14, "Active stock label centers directly under the dial needle")
        shot("02-beat1-cine")

        // Beat 2: Live Split-Compare Proof echoing Cine '85
        next.tap()
        let keepStock = app.buttons["onboarding keep stock"]
        XCTAssertTrue(keepStock.appears(within: 6), "Beat 2 shows Keep Cine CTA")
        usleep(700_000)
        let splitView = app.otherElements["onboarding split compare"]
        XCTAssertTrue(splitView.exists, "Beat 2 shows interactive Original vs Cine split view")
        XCTAssertLessThanOrEqual(keepStock.frame.maxY, screen.maxY, "Beat 2 CTA fits cleanly on screen")
        shot("03-beat2-split")

        // Beat 3: Personalized Paywall Bridge (Annual 7-Day Trial + Lifetime)
        keepStock.tap()
        let paywallCTA = app.buttons["onboarding paywall cta"]
        XCTAssertTrue(paywallCTA.appears(within: 6), "Beat 3 shows Personalized Paywall CTA")
        usleep(750_000)
        XCTAssertGreaterThanOrEqual(paywallCTA.frame.height, 54, "Paywall CTA is >=54pt tall")
        XCTAssertLessThanOrEqual(paywallCTA.frame.maxY, screen.maxY, "Beat 3 Paywall CTA fits cleanly on screen")
        shot("04-beat3-paywall-annual")

        let lifetimeBtn = app.buttons["onboarding plan lifetime"]
        XCTAssertTrue(lifetimeBtn.exists, "Lifetime plan card exists")
        lifetimeBtn.tap()
        usleep(550_000)
        shot("05-beat3-paywall-lifetime")

        // Continue free -> Beat 4: Post-Paywall Primed Viewfinder
        let continueFree = app.buttons["onboarding continue free"]
        XCTAssertTrue(continueFree.exists && continueFree.frame.height >= 44, "Continue free exit is >=44pt")
        continueFree.tap()

        let openCam = app.buttons["onboarding open camera"]
        let notNow = app.buttons["onboarding not now"]
        XCTAssertTrue(openCam.appears(within: 6), "Beat 4 shows Open Viewfinder CTA")
        usleep(750_000)
        XCTAssertGreaterThanOrEqual(openCam.frame.height, 54, "Open Viewfinder CTA is >=54pt tall")
        XCTAssertTrue(notNow.exists && notNow.frame.height >= 44, "Not now escape is >=44pt")
        XCTAssertLessThanOrEqual(notNow.frame.maxY, screen.maxY, "Beat 4 controls fit cleanly on screen")
        shot("06-beat4-viewfinder")

        // Tap Open Viewfinder -> dissolves into live viewfinder on free Point & Shoot '95 (since user tapped Continue free)
        openCam.tap()
        let viewfinder = app.otherElements["viewfinder"]
        XCTAssertTrue(viewfinder.appears(within: 10), "Open Viewfinder enters live camera")
        XCTAssertEqual(viewfinder.value as? String, "compact", "Continuing free loads Point & Shoot '95 instead of silently unlocking Pro Cine '85")
        usleep(700_000)
        shot("07-live-camera-free")

        // Relaunch without -resetOnboarding: persistence skips onboarding automatically
        app.terminate()
        app.launchArguments = ["-scene", URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Scenes/park.jpg").path]
        app.launch()
        XCTAssertTrue(viewfinder.appears(within: 10), "Persisted @AppStorage skips onboarding on second launch")
        XCTAssertFalse(next.exists, "Onboarding does not reappear after completion")
    }
}
