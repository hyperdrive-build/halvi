// The verify walk: the camera as Paul meets it, on the Simulator's stand-in scene; a screenshot at each step. The
// viewfinder never stops moving, so appears(within:) would spend its whole second waiting for a still screen after
// every pick and save; those two waits look every 50 ms and end the moment they hold.
import XCTest

@MainActor
final class Shoot: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var shots = 0

    override func setUp() async throws {
        continueAfterFailure = false
        app.launchArguments = ["-skipOnboarding", "-scene", URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Scenes/park.jpg").path, "-timing", "YES", "-tilt", "3"]
        app.launch()
    }

    private func shot(_ name: String) {
        shots += 1
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = String(format: "%02d-%@", shots, name)
        a.lifetime = .keepAlways
        add(a)
    }

    private var viewfinder: XCUIElement { app.otherElements["viewfinder"] }
    private var last: XCUIElement { app.buttons["Last photo"] }

    private func picked(_ id: String) -> Bool { until(within: 5) { viewfinder.exists && viewfinder.value as? String == id } }

    private func saved(_ n: Int, _ why: String, timeout: Double = 20) {
        let r = until(within: timeout) { last.exists && last.value as? String == "\(n) saved" }
        if !r { shot("not-saved") }
        XCTAssertTrue(r, why)
    }

    private func pick(_ name: String, _ id: String) {
        app.pickCamera(id)
    }

    private func closeSheet(_ marker: XCUIElement) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap()
        XCTAssertTrue(marker.leaves(within: 5), "the sheet closes")
    }

    private var album: XCUIElement { app.scrollViews["album"] }
    private var roll: XCUIElement { app.descendants(matching: .any).matching(identifier: "roll").firstMatch }
    private var tag: String { app.staticTexts["camera tag"].label }
    private var photos: XCUIElementQuery { app.buttons.matching(identifier: "album photo") }

    private func openAlbum() {
        last.tap()
        XCTAssertTrue(album.appears(within: 5), "the last photo opens the album")
    }

    private func closeAlbum() {
        app.buttons["album camera"].tap()
        XCTAssertTrue(album.leaves(within: 5), "the camera button goes back to the camera")
        XCTAssertTrue(app.buttons["Shutter"].appears(within: 5))
    }

    private func openPhoto(_ photo: XCUIElement) {
        photo.tap()
        XCTAssertTrue(app.buttons["close roll"].appears(within: 5), "a photo opens alone")
    }

    private func closeRoll() {
        app.buttons["close roll"].tap()
        XCTAssertTrue(app.buttons["close roll"].leaves(within: 5), "the photo closes")
        XCTAssertTrue(album.appears(within: 5), "closing the photo goes back to the album")
    }

    private func openNewest() {
        openAlbum()
        openPhoto(photos.firstMatch)
    }

    private func closeNewest() {
        closeRoll()
        closeAlbum()
    }

    private func menuItem(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'album photo' AND identifier != 'album filter'", name)).firstMatch
    }

    private func shareAndClose(_ name: String) {
        app.buttons["Share"].tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.appears(within: 10), "Share opens the system share sheet")
        shot(name)
        if let close = ["Close", "Cancel"].map({ sheet.buttons[$0] }).first(where: { $0.exists }) {
            close.tap()
        } else {
            app.otherElements["PopoverDismissRegion"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        }
        XCTAssertTrue(sheet.leaves(within: 5), "the share sheet closes, nothing sent")
    }

    private func develop(again which: [(NSPredicate, String)], shot name: String, first: Bool = false) {
        app.buttons["Develop again"].tap()
        XCTAssertTrue(app.scrollViews.images.firstMatch.appears(within: 10), "the library's photos show")
        if app.buttons["OK"].appears(within: first ? 5 : 3) {
            app.buttons["OK"].tap()
            XCTAssertTrue(app.buttons["OK"].leaves(within: 5), "the notice goes")
        }
        let grid = app.scrollViews.containing(.image, identifier: nil).firstMatch
        let check = app.buttons["Develop"]
        XCTAssertFalse(check.isEnabled, "the check waits for a pick")
        for (i, (predicate, what)) in which.enumerated() {
            var photo = app.scrollViews.images.matching(predicate).allElementsBoundByIndex.first { $0.isHittable }
            for up in [true, true, true, true, true, true, true, true, false, false, false, false] where photo == nil {
                if up { grid.swipeUp() } else { grid.swipeDown() }
                _ = grid.appears(within: 2)
                photo = app.scrollViews.images.matching(predicate).allElementsBoundByIndex.first { $0.isHittable }
            }
            XCTAssertNotNil(photo, "\(what) shows in full")
            photo?.tap()
            XCTAssertTrue(until(within: 5) { check.value as? String == "\(i + 1)" }, "the check counts \(i + 1) picked")
        }
        shot(name)
        check.tap()
        let save = app.buttons["save look"]
        XCTAssertTrue(save.appears(within: 15), "picked photos open in the live look studio")
        XCTAssertTrue(app.otherElements["studio look pill"].exists || app.staticTexts["studio look pill"].exists || app.buttons["close look studio"].exists)
        shot("studio-\(name)")
        save.tap()
        XCTAssertTrue(save.leaves(within: 30), "saving develops all picked photos cleanly")
    }

    func testMore() {
        XCTAssertTrue(viewfinder.appears(within: 10))
        app.walkMore(shot)
        XCTAssertTrue(app.buttons["Shutter"].exists, "the camera stays in front")
        let level = app.descendants(matching: .any)["card level"]
        for (tilt, reads, name) in [("0.4", "level", "more-level-level"), ("93", "tilted 3°", "more-level-across")] {
            app.terminate()
            app.launchArguments = ["-skipOnboarding", "-scene", URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Scenes/park.jpg").path, "-tilt", tilt]
            app.launch()
            XCTAssertTrue(app.buttons["More"].appears(within: 10))
            app.buttons["More"].tap()
            app.buttons["Level"].tap()
            XCTAssertTrue(level.appears(within: 3))
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.07)).tap()
            XCTAssertTrue(app.buttons["Level"].leaves(within: 5))
            XCTAssertEqual(level.value as? String, reads, "at \(tilt)° the level reads \(reads)")
            shot(name)
            app.buttons["More"].tap()
            app.buttons["Level"].tap()
            XCTAssertTrue(level.leaves(within: 3))
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.07)).tap()
            XCTAssertTrue(app.buttons["Level"].leaves(within: 5))
        }
    }

    func testShoot() {
        XCTAssertTrue(viewfinder.appears(within: 10))
        XCTAssertEqual(viewfinder.value as? String, "compact", "it opens on Point & Shoot (Warm everyday)")
        XCTAssertTrue(app.buttons["look pill"].exists, "the active look pill shows on the viewfinder")
        shot("camera")
        app.buttons["look pill"].tap()
        XCTAssertTrue(app.scrollViews["camera strip"].appears(within: 5), "tapping the look pill opens the strip")
        app.buttons["look pill"].tap()
        XCTAssertTrue(app.scrollViews["camera strip"].leaves(within: 5), "tapping again closes the strip")
        app.buttons["Flash"].tap()
        XCTAssertEqual(app.buttons["Flash"].value as? String, "on")
        shot("flash-on")
        app.buttons["Camera tools"].tap()
        app.buttons["Timer"].tap()
        XCTAssertTrue(app.buttons["3 seconds"].appears(within: 5), "the timer's choices open in the tools' place")
        shot("timer")
        app.buttons["No timer"].tap()
        app.buttons["Flash"].tap()
        XCTAssertEqual(app.buttons["Flash"].value as? String, "off")

        app.buttons["Shutter"].tap()
        let allow = springboard.alerts.buttons["Allow"].firstMatch
        XCTAssertTrue(allow.appears(within: 10), "the library asks before the first save")
        shot("asks-for-library")
        allow.tap()
        saved(1, "the first shot is saved", timeout: 90)
        shot("first-shot")

        openAlbum()
        XCTAssertEqual(photos.count, 1, "the album holds the first shot")
        shot("album-first")
        openPhoto(photos.firstMatch)
        XCTAssertTrue(roll.exists)
        app.photoMatchesDazz()
        shot("roll")
        shareAndClose("share")
        closeNewest()

        XCTAssertEqual(app.staticTexts["focal length"].label, "24mm", "it opens on 24 mm, native 1x full sensor")
        app.buttons["Focal length"].tap()
        XCTAssertTrue(app.buttons["focal-35"].appears(within: 5), "the focal lengths open in the tools' place")
        shot("focal-lengths")
        app.buttons["focal-35"].tap()
        XCTAssertEqual(app.staticTexts["focal length"].label, "35mm", "35 mm is picked")
        app.buttons["Focal length"].tap()
        viewfinder.pinch(withScale: 1.6, velocity: 1)
        let mm = Int(app.staticTexts["focal length"].label.dropLast(2)) ?? 0
        XCTAssertGreaterThan(mm, 40, "a pinch lengthens the focal length")
        XCTAssertEqual(viewfinder.value as? String, "compact", "a pinch keeps the camera")
        shot("zoom")
        app.pickFocal(24)

        app.buttons["Exposure"].tap()
        let ruler = app.descendants(matching: .any)["exposure ruler"]
        XCTAssertTrue(ruler.appears(within: 5), "the exposure ruler opens in the tools' place")
        ruler.swipeRight()
        XCTAssertNotEqual(app.buttons["Exposure"].value as? String, "0 EV", "a drag on the ruler changes the exposure")
        shot("exposure")
        app.buttons["Reset exposure"].tap()
        XCTAssertEqual(app.buttons["Exposure"].value as? String, "0 EV", "reset puts it back")
        app.buttons["Exposure"].tap()

        app.buttons["Color temperature"].tap()
        let ramp = app.descendants(matching: .any)["temperature ruler"]
        XCTAssertTrue(ramp.appears(within: 5), "the colour temperature opens in the tools' place")
        ramp.swipeRight()
        XCTAssertNotEqual(app.buttons["Color temperature"].value as? String, "auto", "a drag holds a white balance")
        shot("temperature")
        app.buttons["Automatic white balance"].tap()
        XCTAssertEqual(app.buttons["Color temperature"].value as? String, "auto", "A goes back to automatic")
        app.buttons["Color temperature"].tap()

        app.buttons["Timer"].tap()
        app.buttons["3 seconds"].tap()
        XCTAssertEqual(app.buttons["Timer"].value as? String, "3 seconds")
        app.buttons["Shutter"].tap()
        XCTAssertTrue(app.staticTexts["countdown"].appears(within: 2), "the timer counts down")
        shot("countdown")
        saved(2, "the timed shot is saved")
        app.buttons["Timer"].tap()
        app.buttons["No timer"].tap()

        app.buttons["Camera"].tap()
        XCTAssertTrue(app.scrollViews["camera strip"].appears(within: 5), "the camera in use opens the strip of cameras")
        shot("cameras")
        app.samplesAndList(shot: shot)
        app.buttons["Camera"].tap()
        XCTAssertTrue(app.scrollViews["camera strip"].leaves(within: 5), "the camera in use closes the strip")

        var n = 2
        let shelf: [(String, String)] = [
            ("Disposable", "disposable"), ("Half Frame", "halfframe"), ("Instant", "instant"), ("Digicam", "digicam"),
            ("Mono 400", "mono"), ("Square 120", "square"), ("Cine", "cine"), ("Toy", "toy"), ("Slide", "slide"),
            ("Expired", "expired"),
        ]
        for (name, id) in shelf {
            pick(name, id)
            shot("camera-\(id)")
            app.buttons["Shutter"].tap()
            n += 1
            saved(n, "\(name)'s shot is saved")
            if id == "instant" || id == "halfframe" || id == "digicam" {
                openNewest()
                shot("\(id)-photo")
                closeNewest()
            }
        }

        openAlbum()
        XCTAssertEqual(photos.count, n, "the album shows every photo taken, the Half Frame pair as one")
        XCTAssertEqual(photos.firstMatch.label, "Expired", "the newest first")
        shot("album")
        app.buttons["album filter"].tap()
        let instant = menuItem("Instant")
        XCTAssertTrue(instant.appears(within: 5), "the menu offers each camera with photos")
        XCTAssertTrue(menuItem("All Photos").exists, "the menu offers all photos")
        shot("album-menu")
        instant.tap()
        XCTAssertTrue(until(within: 5) { photos.count == 1 }, "picking a camera shows only its photos")
        XCTAssertEqual(photos.firstMatch.label, "Instant")
        shot("album-instant")
        openPhoto(photos.firstMatch)
        XCTAssertTrue(tag.hasPrefix("Instant "), "the photo tapped is the one opened, its camera named on its tag")
        closeRoll()
        app.buttons["album filter"].tap()
        let all = menuItem("All Photos")
        XCTAssertTrue(all.appears(within: 5))
        all.tap()
        XCTAssertTrue(until(within: 5) { photos.count == n }, "All Photos shows every photo again")

        app.buttons["Select"].tap()
        XCTAssertTrue(app.staticTexts["checked"].appears(within: 5), "the checked box starts selecting")
        XCTAssertEqual(app.staticTexts["checked"].label, "0 Selected")
        photos.element(boundBy: 0).tap()
        photos.element(boundBy: 1).tap()
        photos.element(boundBy: 2).tap()
        photos.element(boundBy: 2).tap()
        XCTAssertEqual(app.staticTexts["checked"].label, "2 Selected", "a tap checks a photo, a second unchecks it")
        XCTAssertTrue(photos.element(boundBy: 0).isSelected && photos.element(boundBy: 1).isSelected && !photos.element(boundBy: 2).isSelected)
        shot("album-selecting")
        shareAndClose("album-share")
        app.buttons["Delete"].tap()
        let ask = app.alerts.firstMatch
        XCTAssertTrue(ask.appears(within: 5), "Delete asks first")
        XCTAssertTrue(ask.staticTexts["They stay in your photo library."].exists, "it says they stay in the library")
        shot("album-delete")
        ask.buttons["Delete"].tap()
        XCTAssertTrue(ask.leaves(within: 5))
        XCTAssertTrue(until(within: 5) { photos.count == n - 2 }, "Delete takes them out of the album")
        XCTAssertEqual(photos.firstMatch.label, "Toy", "the two newest are gone")
        XCTAssertFalse(app.staticTexts["checked"].exists, "selecting ends")

        openPhoto(photos.firstMatch)
        XCTAssertTrue(tag.hasPrefix("Toy "), "the photo tapped is the one opened")
        app.photoMatchesDazz()
        shot("photo")
        roll.swipeLeft()
        XCTAssertTrue(until(within: 5) { tag.hasPrefix("Cine ") }, "a swipe across shows the next photo")
        app.buttons["Favourite"].tap()
        XCTAssertTrue(until(within: 3) { app.buttons["Favourite"].isSelected }, "the heart marks it a favourite")
        shot("photo-favourite")
        roll.swipeRight()
        XCTAssertTrue(until(within: 5) { tag.hasPrefix("Toy ") }, "a swipe back shows the one before")
        XCTAssertFalse(app.buttons["Favourite"].isSelected, "the heart is the photo's own")
        app.buttons["Delete"].tap()
        let one = app.alerts.firstMatch
        XCTAssertTrue(one.appears(within: 5), "Delete asks first")
        XCTAssertTrue(one.staticTexts["It stays in your photo library."].exists, "it says it stays in the library")
        shot("photo-delete")
        one.buttons["Delete"].tap()
        XCTAssertTrue(one.leaves(within: 5))
        XCTAssertTrue(until(within: 5) { tag.hasPrefix("Cine ") }, "the next photo shows in the deleted one's place")
        XCTAssertTrue(app.buttons["Favourite"].isSelected)
        roll.swipeLeft()
        XCTAssertTrue(until(within: 5) { tag.hasPrefix("Square 120 ") })
        app.buttons["Favourite"].tap()
        XCTAssertTrue(until(within: 3) { app.buttons["Favourite"].isSelected }, "a second favourite")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        XCTAssertTrue(app.buttons["close roll"].leaves(within: 5), "a swipe down closes the photo")
        XCTAssertTrue(album.appears(within: 5))
        XCTAssertTrue(until(within: 5) { photos.count == n - 3 }, "Delete took it out of the album")
        app.buttons["album filter"].tap()
        let favourites = menuItem("Favourites")
        XCTAssertTrue(favourites.appears(within: 5), "the menu offers Favourites once a photo is hearted")
        shot("album-menu-favourites")
        favourites.tap()
        XCTAssertTrue(until(within: 5) { photos.count == 2 }, "Favourites shows only the hearted photos")
        XCTAssertEqual(photos.firstMatch.label, "Cine")
        shot("album-favourites")
        openPhoto(photos.firstMatch)
        XCTAssertTrue(app.buttons["Favourite"].isSelected, "the heart stays with the photo")
        app.buttons["Favourite"].tap()
        XCTAssertTrue(until(within: 3) { !app.buttons["Favourite"].isSelected }, "a second tap takes the heart off")
        XCTAssertTrue(tag.hasPrefix("Cine ") && app.buttons["Delete"].exists, "the photo stays in view, though Favourites no longer holds it")
        shot("photo-unhearted")
        roll.swipeLeft()
        XCTAssertTrue(until(within: 5) { tag.hasPrefix("Square 120 ") }, "a swipe still reaches the other favourite")
        XCTAssertTrue(app.buttons["Favourite"].isSelected)
        roll.swipeRight()
        XCTAssertTrue(until(within: 5) { tag.hasPrefix("Cine ") })
        app.buttons["Delete"].tap()
        XCTAssertTrue(one.appears(within: 5), "Delete asks first")
        one.buttons["Delete"].tap()
        XCTAssertTrue(until(within: 5) { tag.hasPrefix("Square 120 ") }, "the next of the photos it opened over shows")
        app.buttons["Delete"].tap()
        XCTAssertTrue(one.appears(within: 5), "Delete asks first")
        one.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["close roll"].leaves(within: 5), "deleting the last photo shown closes it")
        XCTAssertTrue(album.appears(within: 5))
        XCTAssertTrue(until(within: 5) { photos.count == n - 5 }, "with no favourite left, the album shows all its photos again")
        var kept = n - 5
        album.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: album.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        XCTAssertTrue(album.leaves(within: 5), "a pull down goes back to the camera")
        XCTAssertTrue(app.buttons["Shutter"].appears(within: 5))

        XCTAssertLessThanOrEqual(app.buttons["Camera settings"].frame.maxY, app.windows.firstMatch.frame.maxY - 34,
                                 "the settings bar sits above the home indicator's strip, where a tap reaches it")
        viewfinder.swipeRight()
        XCTAssertTrue(picked("toy"), "a swipe across the viewfinder picks the camera beside")
        app.buttons["Camera settings"].tap()
        XCTAssertTrue(app.staticTexts["no date back"].appears(within: 5), "Toy has no date stamp")
        closeSheet(app.staticTexts["no date back"])
        viewfinder.swipeLeft()
        XCTAssertTrue(picked("expired"), "a swipe the other way picks the camera back")
        app.buttons["Camera settings"].tap()
        XCTAssertTrue(app.buttons["No date stamp"].appears(within: 5))
        app.buttons["No date stamp"].tap()
        XCTAssertTrue(app.buttons["No date stamp"].isSelected, "the stamp is off")
        shot("stamp-off")
        app.buttons["Date stamp"].tap()
        XCTAssertTrue(app.buttons["Date stamp"].isSelected, "the stamp is on again")
        app.buttons["Today's date"].tap()
        XCTAssertTrue(app.buttons["Today's date"].isSelected, "today's date is picked")
        app.buttons["The date the photo was taken"].tap()
        XCTAssertTrue(app.buttons["The date the photo was taken"].isSelected, "the date taken is picked again")
        app.buttons["No film flaws"].tap()
        XCTAssertTrue(app.buttons["No film flaws"].isSelected, "film flaws can be turned off")
        app.buttons["Film flaws"].tap()
        XCTAssertTrue(app.buttons["Film flaws"].isSelected, "film flaws are on again")
        shot("camera-settings")
        closeSheet(app.buttons["Date stamp"])

        let today = Date().formatted(.dateTime.month(.wide).day(.twoDigits).locale(Locale(identifier: "en_US")))
        let film = NSPredicate(format: "label BEGINSWITH 'Photo,' AND label CONTAINS %@", today)
        let of2009 = NSPredicate(format: "label BEGINSWITH 'Photo,' AND label CONTAINS ', 2009,'")
        let of2011 = NSPredicate(format: "label BEGINSWITH 'Photo,' AND label CONTAINS 'March 12, 2011,'")
        pick("Mono 400", "mono")
        develop(again: [(film, "one of today's film photos"), (of2009, "the Simulator's own photo of 2009")], shot: "picker", first: true)
        n += 2
        kept += 2
        saved(n, "both photos developed again are saved")
        XCTAssertTrue(last.isEnabled, "the newest develop is the last photo")
        pick("Half Frame", "halfframe")
        develop(again: [(of2011, "the Simulator's own photo of 2011")], shot: "picker-half-frame")
        n += 1
        kept += 1
        saved(n, "the half-frame version is saved")
        openNewest()
        shot("develop-again-photo")
        app.buttons["Try looks"].tap()
        let reSave = app.buttons["save look"]
        XCTAssertTrue(reSave.appears(within: 10), "Try looks opens the live look studio from the photo's clean original")
        shot("relook-studio")
        let strip = app.scrollViews["camera strip"]
        let cineBtn = app.buttons["camera-cine"]
        for _ in 0..<4 where !strip.frame.insetBy(dx: 40, dy: 0).contains(CGPoint(x: cineBtn.frame.midX, y: strip.frame.midY)) {
            if cineBtn.frame.midX < strip.frame.midX { strip.swipeRight() } else { strip.swipeLeft() }
            _ = cineBtn.appears(within: 1)
        }
        cineBtn.tap()
        reSave.tap()
        XCTAssertTrue(reSave.leaves(within: 30), "saving a re-looked photo finishes")
        n += 1
        kept += 1
        XCTAssertTrue(until(within: 5) { tag.hasPrefix("Cine ") }, "the re-looked photo opens in the roll")
        shot("relook-saved")
        app.buttons["Favourite"].tap()
        XCTAssertTrue(until(within: 3) { app.buttons["Favourite"].isSelected })
        closeRoll()
        app.buttons["album camera"].tap()
        XCTAssertTrue(album.leaves(within: 5), "the camera button goes back to the camera")
        XCTAssertTrue(app.buttons["Shutter"].appears(within: 5), "the album's camera goes back to the camera")
        shot("back-to-camera")

        app.terminate()
        app.launch()
        XCTAssertTrue(viewfinder.appears(within: 10))
        XCTAssertTrue(last.isEnabled, "the last photo shows the album's newest at launch")
        openAlbum()
        XCTAssertEqual(photos.count, kept, "the album keeps its photos when the app is opened again")
        XCTAssertEqual(photos.firstMatch.label, "Cine", "the newest first")
        shot("album-relaunched")
        app.buttons["album filter"].tap()
        let hearted = menuItem("Favourites")
        XCTAssertTrue(hearted.appears(within: 5), "the heart is still there when the app is opened again")
        hearted.tap()
        XCTAssertTrue(until(within: 5) { photos.count == 1 && photos.firstMatch.label == "Cine" }, "the hearted photo, alone")
        closeAlbum()
    }

}
