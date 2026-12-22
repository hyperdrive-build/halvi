// Trust-First E2E Pilot & FTR Gates 2+3 walkthrough:
// 1. testCaptureEditReopenProof: live 3-task persona walk (Mono 400 B&W capture -> Album -> Roll ->
//    Look Studio switch to warm color stock + Split Compare + Tune + Save -> cold terminate & reopen persistence).
// 2. testFTRUsabilityCrawl: 375pt iPhone SE en+de AX usability crawl across 5 states checking truncation,
//    clipping/overlap, and <44pt tap targets.
import XCTest

@MainActor
final class TrustE2EWalk: XCTestCase {
    private var scenePath: String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Scenes/park.jpg").path
    }

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testCaptureEditReopenProof() {
        let app = XCUIApplication()
        app.launchArguments = ["-skipOnboarding", "-unlockPro", "-scene", scenePath, "-library", "NO", "-emptyAlbum", "YES"]
        XCUIDevice.shared.orientation = .portrait
        app.launch()

        // Task 1: Live viewfinder -> open All Cameras gallery -> pick Mono 400 (B&W) -> capture -> verify saved
        let viewfinder = app.otherElements["viewfinder"]
        XCTAssertTrue(viewfinder.waitForExistence(timeout: 12), "Live viewfinder ready")
        usleep(500_000)

        if app.buttons["look pill"].waitForExistence(timeout: 4) {
            app.buttons["look pill"].tap()
            usleep(600_000)
            if app.buttons["List"].waitForExistence(timeout: 4) {
                app.buttons["List"].tap()
                usleep(700_000)
                if !app.buttons["card-mono"].exists || app.buttons["card-mono"].frame.minY > app.windows.firstMatch.frame.height - 60 {
                    app.swipeUp(); usleep(500_000)
                }
                if app.buttons["card-mono"].waitForExistence(timeout: 4) {
                    app.buttons["card-mono"].tap()
                    usleep(900_000)
                }
            }
        }

        let shutter = app.buttons["Shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 8), "Shutter visible")
        shutter.tap()

        let albumBtn = app.buttons["Last photo"]
        XCTAssertTrue(until(within: 10) { albumBtn.exists && albumBtn.isEnabled }, "Shot saved to Album")
        usleep(700_000)

        // Task 2: Open Album -> Roll -> Look Studio -> switch from B&W Mono 400 to warm color Point & Shoot -> Split + Tune + Save
        albumBtn.tap()
        let firstPhoto = app.buttons["album photo"].firstMatch
        XCTAssertTrue(firstPhoto.waitForExistence(timeout: 10), "Album displays captured photo")
        usleep(800_000)
        firstPhoto.tap()

        let tryLooks = app.buttons["try looks"]
        XCTAssertTrue(tryLooks.waitForExistence(timeout: 8), "Roll opened")
        usleep(700_000)
        tryLooks.tap()

        let saveLook = app.buttons["save look"]
        XCTAssertTrue(saveLook.waitForExistence(timeout: 10), "Look Studio opened")
        usleep(800_000)

        // Tap warm color stock Expired '89 directly in Look Studio's own CameraStrip (never the background camera!)
        let expiredBtn = app.buttons["studio-camera-expired"]
        XCTAssertTrue(expiredBtn.waitForExistence(timeout: 5), "Look Studio Expired stock visible")
        expiredBtn.tap()
        usleep(1_400_000)

        if app.buttons["split compare toggle"].waitForExistence(timeout: 4) {
            app.buttons["split compare toggle"].tap()
            usleep(1_600_000)
        }
        if app.buttons["tune toggle"].waitForExistence(timeout: 4) {
            app.buttons["tune toggle"].tap()
            usleep(1_600_000)
        }
        saveLook.tap()
        XCTAssertTrue(tryLooks.waitForExistence(timeout: 15), "Returned to Roll after Look Studio save")
        usleep(1_600_000)

        // Task 3: Cold terminate & reopen -> verify BOTH B&W + warm color prints persisted in Album & reopen full-res
        app.terminate()
        usleep(500_000)

        let reopened = XCUIApplication()
        reopened.launchArguments = ["-skipOnboarding", "-unlockPro", "-scene", scenePath, "-library", "NO"]
        reopened.launch()

        XCTAssertTrue(reopened.otherElements["viewfinder"].waitForExistence(timeout: 12), "Reopened straight into viewfinder")
        let reopenAlbum = reopened.buttons["Last photo"]
        XCTAssertTrue(until(within: 10) { reopenAlbum.exists && reopenAlbum.isEnabled }, "Saved photos persisted across reopen")
        reopenAlbum.tap()

        let persistedPhoto = reopened.buttons["album photo"].firstMatch
        XCTAssertTrue(persistedPhoto.waitForExistence(timeout: 10), "Persisted photos visible in Album on reopen")
        XCTAssertEqual(reopened.buttons.matching(identifier: "album photo").count, 2, "Both original B&W and edited warm print persisted")
        usleep(1_800_000)
        persistedPhoto.tap()

        XCTAssertTrue(reopened.buttons["try looks"].waitForExistence(timeout: 8), "Full-res photo reopened in Roll")
        usleep(2_200_000)
    }

    func testFTRUsabilityCrawl() {
        let lang = ProcessInfo.processInfo.environment["FTR_CRAWL_LANG"] ?? "en"
        let locale = lang == "de" ? "de_DE" : "en_US"
        let app = XCUIApplication()
        app.launchArguments = [
            "-skipOnboarding", "-unlockPro", "-scene", scenePath, "-library", "NO", "-emptyAlbum", "YES",
            "-AppleLanguages", "(\(lang))", "-AppleLocale", locale,
        ]
        XCUIDevice.shared.orientation = .portrait
        app.launch()

        let screen = app.windows.firstMatch.frame
        var truncated: [String] = []
        var clipped: [String] = []
        var sub44: [String] = []
        var visited: [String] = []

        func onScreen(_ f: CGRect) -> Bool {
            f.width > 1 && f.height > 1 &&
            f.maxX > 2 && f.minX < screen.width - 2 &&
            f.maxY > 2 && f.minY < screen.height - 2
        }

        // Controls belonging strictly to the active foreground screen (excluding occluded views behind fullScreenCover)
        let screenOwnPrefixes: [String: Set<String>] = [
            "resting_viewfinder": ["look pill", "More", "Shutter", "Last photo", "Import", "Timer", "Flash", "Flip", "Temperature", "Exposure"],
            "camera_strip_midflow": ["look pill", "More", "Shutter", "Samples", "List", "Close"],
            "camera_gallery_sheet": ["card-", "star-", "All", "35mm", "120", "Instant", "Digital", "xmark"],
            "album_grid": ["album photo", "album filter", "album camera", "checkmark.square"],
            "look_studio_split_tune": ["close look studio", "save look", "stocks tab", "tune toggle", "split compare toggle", "studio date toggle", "studio flaws toggle", "Exposure", "Warmth", "Film"],
        ]

        func belongsToState(_ id: String, _ state: String) -> Bool {
            guard let allow = screenOwnPrefixes[state] else { return true }
            return allow.contains { id == $0 || id.hasPrefix($0) }
        }

        func inspect(_ state: String) {
            usleep(450_000)
            visited.append(state)
            let texts = app.staticTexts.allElementsBoundByIndex
            for t in texts where t.exists {
                let f = t.frame
                guard onScreen(f) else { continue }
                let lbl = t.label.trimmingCharacters(in: .whitespacesAndNewlines)
                if lbl.contains("…") || lbl.contains("...") {
                    if lbl != "···" && lbl != "..." { truncated.append("\(state):\(lbl)") }
                }
            }
            let btns = app.buttons.allElementsBoundByIndex
            var frames: [(String, CGRect)] = []
            for b in btns where b.exists {
                let f = b.frame
                guard onScreen(f) else { continue }
                let id = b.identifier.isEmpty ? b.label : b.identifier
                guard belongsToState(id, state) else { continue }
                let inScrollMargin = (f.minX < 0 || f.maxX > screen.width || f.minY < 0 || f.maxY > screen.height)
                if inScrollMargin && !id.hasPrefix("camera-") && !id.hasPrefix("card-") && !id.hasPrefix("star-") {
                    clipped.append("\(state):\(id)")
                }
                if !inScrollMargin && (f.width < 43.5 || f.height < 43.5) {
                    if f.minY > 44 && f.maxY < screen.height - 20 {
                        sub44.append("\(state):\(id)(\(Int(f.width))x\(Int(f.height)))")
                    }
                }
                if !inScrollMargin { frames.append((id, f)) }
            }
            for i in 0..<frames.count {
                for j in (i + 1)..<frames.count {
                    let inter = frames[i].1.intersection(frames[j].1)
                    if !inter.isNull && inter.width > 8 && inter.height > 8 {
                        let aArea = frames[i].1.width * frames[i].1.height
                        let bArea = frames[j].1.width * frames[j].1.height
                        let iArea = inter.width * inter.height
                        if iArea < min(aArea, bArea) * 0.75 {
                            clipped.append("\(state):overlap(\(frames[i].0),\(frames[j].0))")
                        }
                    }
                }
            }
        }

        // State 1: Resting viewfinder
        XCTAssertTrue(app.otherElements["viewfinder"].waitForExistence(timeout: 12))
        inspect("resting_viewfinder")

        // State 2: Camera strip mid-flow
        if app.buttons["look pill"].waitForExistence(timeout: 4) {
            app.buttons["look pill"].tap()
            inspect("camera_strip_midflow")
        }

        // State 3: 11-Camera Visual Gallery sheet
        if app.buttons["List"].waitForExistence(timeout: 4) {
            app.buttons["List"].tap()
            inspect("camera_gallery_sheet")
            if app.buttons["card-compact"].waitForExistence(timeout: 4) {
                app.buttons["card-compact"].tap()
                usleep(400_000)
            }
        }

        // State 4 & 5: Capture 1 tap -> Album -> Roll -> Look Studio Split + Tune
        let shutter = app.buttons["Shutter"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 8))
        shutter.tap()
        let albumBtn = app.buttons["Last photo"]
        XCTAssertTrue(until(within: 10) { albumBtn.exists && albumBtn.isEnabled })
        albumBtn.tap()
        inspect("album_grid")
        let firstPhoto = app.buttons["album photo"].firstMatch
        if firstPhoto.waitForExistence(timeout: 6) {
            firstPhoto.tap()
            if app.buttons["try looks"].waitForExistence(timeout: 6) {
                app.buttons["try looks"].tap()
                if app.buttons["split compare toggle"].waitForExistence(timeout: 6) {
                    app.buttons["split compare toggle"].tap()
                }
                if app.buttons["tune toggle"].waitForExistence(timeout: 4) {
                    app.buttons["tune toggle"].tap()
                }
                inspect("look_studio_split_tune")
            }
        }

        let summary: [String: Any] = [
            "lang": lang,
            "viewport": "\(Int(screen.width))x\(Int(screen.height))",
            "states": visited,
            "truncated": truncated,
            "clipped": clipped,
            "sub44": sub44,
        ]
        if let data = try? JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            try? str.write(toFile: "/tmp/ftr-crawl-\(lang).json", atomically: true, encoding: .utf8)
            print("FTR_CRAWL_JSON:\(str)")
        }
    }
}
