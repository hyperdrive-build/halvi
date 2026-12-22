import XCTest

@MainActor
final class Phone: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var shots = 0

    private func shot(_ name: String) {
        shots += 1
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = String(format: "%02d-%@", shots, name)
        a.lifetime = .keepAlways
        add(a)
    }

    private func allow() {
        let allow = springboard.alerts.buttons["Allow"].firstMatch
        if allow.appears(within: 4) { allow.tap() }
    }

    private func saved(_ n: Int, _ why: String) {
        let p = NSPredicate(format: "value == %@", "\(n) saved")
        let r = XCTWaiter().wait(for: [expectation(for: p, evaluatedWith: app.buttons["Last photo"])], timeout: 30)
        if r != .completed { shot("not-saved") }
        XCTAssertEqual(r, .completed, why)
    }

    private func turn(_ o: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = o
        sleep(2)
    }

    func testVolumeShutterAndLandscape() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("the volume buttons and turning the phone need an iPhone")
        #else
        continueAfterFailure = false
        app.launchArguments = ["-skipOnboarding", "-timing", "YES", "-library", "NO", "-emptyAlbum", "YES"]
        turn(.portrait)
        app.launch()
        allow()
        let shutter = app.buttons["Shutter"]
        XCTAssertTrue(shutter.appears(within: 10))
        let enabled = NSPredicate(format: "isEnabled == true")
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: enabled, evaluatedWith: shutter)], timeout: 10), .completed, "the camera is allowed")
        app.pickCamera("disposable")
        sleep(2)
        shot("portrait")

        XCUIDevice.shared.press(.volumeDown)
        allow()
        saved(1, "a volume-button press takes the photo")

        turn(.landscapeLeft)
        shot("landscape-left")
        XCUIDevice.shared.press(.volumeDown)
        saved(2, "the volume button shoots across")

        turn(.landscapeRight)
        shutter.tap()
        saved(3, "the shutter shoots across the other way")

        app.pickCamera("halfframe")
        XCUIDevice.shared.press(.volumeDown)
        saved(4, "a half-frame photo shot across is saved")
        turn(.portrait)
        app.buttons["Last photo"].tap()
        let newest = app.buttons.matching(identifier: "album photo").firstMatch
        XCTAssertTrue(newest.appears(within: 5), "the last photo opens the album")
        newest.tap()
        XCTAssertTrue(app.buttons["close roll"].appears(within: 5), "the newest photo opens alone")
        shot("half-frame-across")
        app.buttons["close roll"].tap()
        app.buttons["album camera"].tap()
        XCTAssertTrue(shutter.appears(within: 5), "the camera button goes back to the camera")

        app.pickCamera("disposable")
        app.buttons["Camera tools"].tap()
        app.buttons["Focal length"].tap()
        let wide = app.buttons["focal-13"]
        XCTAssertTrue(wide.appears(within: 5), "the ultra wide lens is offered")
        wide.tap()
        app.buttons["Focal length"].tap()
        sleep(1)
        shot("focal-13")
        shutter.tap()
        saved(5, "a photo through the ultra wide is saved")
        app.pickFocal(24)
        app.otherElements["viewfinder"].pinch(withScale: 2, velocity: 1)
        sleep(1)
        shot("pinched")
        app.pickFocal(35)

        #endif
    }

    func testDevelopAgainOpensAndCloses() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("the simulator's walk picks and develops; the phone's library is never picked from")
        #else
        continueAfterFailure = false
        app.launchArguments = ["-skipOnboarding", "-timing", "YES", "-library", "NO", "-emptyAlbum", "YES"]
        turn(.portrait)
        app.launch()
        allow()
        XCTAssertTrue(app.buttons["Camera tools"].appears(within: 10))
        app.buttons["Camera tools"].tap()
        XCTAssertTrue(app.buttons["Develop again"].appears(within: 10))
        app.buttons["Develop again"].tap()
        XCTAssertTrue(app.scrollViews.images.firstMatch.appears(within: 10), "the library's photos show")
        if app.buttons["OK"].appears(within: 2) { app.buttons["OK"].tap() }
        XCTAssertFalse(app.buttons["Develop"].isEnabled, "the check waits for a pick")
        app.buttons["Close"].tap()
        XCTAssertTrue(app.buttons["Shutter"].appears(within: 5), "Close goes back to the camera")
        XCTAssertTrue(app.scrollViews.images.firstMatch.leaves(within: 5), "the library is gone")
        shot("develop-again-closed")
        #endif
    }

    func testAlbum() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("this walk is the test iPhone's, through its own camera")
        #else
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-skipOnboarding", "-timing", "YES", "-library", "NO"]
        app.launch()
        noAlert("at launch")
        let last = app.buttons["Last photo"], shutter = app.buttons["Shutter"]
        let album = app.scrollViews["album"], photos = app.buttons.matching(identifier: "album photo")
        XCTAssertTrue(app.otherElements["viewfinder"].appears(within: 10), "the camera opens")
        XCTAssertTrue(until(within: 10) { shutter.isEnabled }, "the camera is allowed")
        let wasEmpty = !last.isEnabled
        let shelf = [("disposable", "Disposable"), ("mono", "Mono 400"), ("square", "Square 120")]
        for (i, (id, _)) in shelf.enumerated() {
            app.pickCamera(id)
            sleep(1)
            shutter.tap()
            noAlert("after \(id)'s shot")
            XCTAssertTrue(until(within: 60) { last.value as? String == "\(i + 1) saved" }, "\(id)'s shot develops")
        }

        func openAlbum() {
            last.tap()
            XCTAssertTrue(album.appears(within: 5), "the last photo opens the album")
        }
        func delete(_ n: Int) {
            app.buttons["Select"].tap()
            XCTAssertTrue(app.staticTexts["checked"].appears(within: 5), "the checked box starts selecting")
            for i in 0..<n { photos.element(boundBy: i).tap() }
            XCTAssertEqual(app.staticTexts["checked"].label, "\(n) Selected")
            if n == 2 { sleep(1); attach("album-selecting") }
            app.buttons["Delete"].tap()
            let ask = app.alerts.firstMatch
            XCTAssertTrue(ask.appears(within: 5), "Delete asks first")
            XCTAssertFalse(ask.staticTexts.containing(NSPredicate(format: "label CONTAINS 'photo library'")).firstMatch.exists,
                           "with the library off, it doesn't speak of the library")
            ask.buttons["Delete"].tap()
            XCTAssertTrue(ask.leaves(within: 5))
        }

        openAlbum()
        XCTAssertEqual(photos.element(boundBy: 0).label, "Square 120", "the newest first")
        XCTAssertEqual(photos.element(boundBy: 1).label, "Mono 400")
        XCTAssertEqual(photos.element(boundBy: 2).label, "Disposable")
        attach("album-grid")
        photos.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["close roll"].appears(within: 5), "a photo opens from the album")
        attach("album-photo")
        app.buttons["close roll"].tap()
        XCTAssertTrue(app.buttons["album filter"].appears(within: 5), "Close goes back to the album")
        app.buttons["album filter"].tap()
        let item = app.buttons.matching(NSPredicate(format: "label == 'Mono 400' AND identifier != 'album photo' AND identifier != 'album filter'")).firstMatch
        XCTAssertTrue(item.appears(within: 5), "the menu offers each camera with photos")
        attach("album-menu")
        item.tap()
        XCTAssertTrue(until(within: 5) { photos.firstMatch.label == "Mono 400" }, "picking a camera shows its photos")
        XCTAssertTrue(photos.allElementsBoundByIndex.allSatisfy { $0.label == "Mono 400" }, "only its photos")
        attach("album-filtered")
        app.buttons["album filter"].tap()
        let all = app.buttons.matching(NSPredicate(format: "label == 'All Photos' AND identifier != 'album filter'")).firstMatch
        XCTAssertTrue(all.appears(within: 5))
        all.tap()
        XCTAssertTrue(until(within: 5) { photos.firstMatch.label == "Square 120" }, "All Photos shows every photo again")

        delete(2)
        XCTAssertTrue(until(within: 5) { photos.firstMatch.label == "Disposable" }, "Delete takes the two newest out of the album")
        attach("album-after-delete")

        app.terminate()
        app.launch()
        noAlert("at relaunch")
        XCTAssertTrue(shutter.appears(within: 10))
        XCTAssertTrue(last.isEnabled, "the last photo shows the album's newest at launch")
        openAlbum()
        XCTAssertEqual(photos.firstMatch.label, "Disposable", "the album keeps what was left when the app opens again")
        attach("album-relaunched")

        delete(1)
        if wasEmpty {
            XCTAssertTrue(until(within: 5) { photos.count == 0 }, "the album is empty again")
        }
        app.buttons["album camera"].tap()
        XCTAssertTrue(album.leaves(within: 5), "the camera button goes back to the camera")
        if wasEmpty { XCTAssertFalse(last.isEnabled, "nothing of the walk is left in the album") }
        #endif
    }

    func testSamples() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("the samples and list on the test iPhone's own screen, 390 pt wide")
        #else
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-skipOnboarding", "-timing", "YES", "-library", "NO"]
        app.launch()
        allow()
        app.buttons["Camera"].tap()
        XCTAssertTrue(app.scrollViews["camera strip"].appears(within: 5), "the camera in use opens the strip of cameras")
        shot("cameras")
        app.samplesAndList(shot: shot)
        app.buttons["Camera"].tap()
        XCTAssertTrue(app.scrollViews["camera strip"].leaves(within: 5), "the camera in use closes the strip")
        #endif
    }

    func testPlainOpen() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("the plain open is of the very build that goes on to Paul's iPhone, on the test iPhone")
        #else
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-skipOnboarding"]
        app.launch()
        noAlert("at a plain open")
        sleep(12)
        XCTAssertEqual(app.state, .runningForeground, "opened with nothing passed to it, it is still running 12 s later")
        XCTAssertTrue(app.buttons["Shutter"].exists, "the camera is in front")
        attach("plain-open")
        #endif
    }

    func testPhoto() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("this walk is the test iPhone's, through its own camera")
        #else
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-skipOnboarding", "-timing", "YES", "-library", "NO"]
        app.launch()
        noAlert("at launch")
        let last = app.buttons["Last photo"], shutter = app.buttons["Shutter"]
        let album = app.scrollViews["album"], photos = app.buttons.matching(identifier: "album photo")
        let roll = app.descendants(matching: .any).matching(identifier: "roll").firstMatch
        let close = app.buttons["close roll"], heart = app.buttons["Favourite"]
        func tag() -> String { app.staticTexts["camera tag"].label }
        XCTAssertTrue(app.otherElements["viewfinder"].appears(within: 10), "the camera opens")
        XCTAssertTrue(until(within: 10) { shutter.isEnabled }, "the camera is allowed")
        for (i, id) in ["disposable", "mono", "square"].enumerated() {
            app.pickCamera(id)
            sleep(1)
            shutter.tap()
            noAlert("after \(id)'s shot")
            XCTAssertTrue(until(within: 60) { last.value as? String == "\(i + 1) saved" }, "\(id)'s shot develops")
        }
        last.tap()
        XCTAssertTrue(album.appears(within: 5), "the last photo opens the album")
        let before = photos.count - 3

        photos.firstMatch.tap()
        XCTAssertTrue(close.appears(within: 5), "a photo opens alone")
        XCTAssertTrue(tag().hasPrefix("Square 120 "), "the newest opens, its camera named on its tag")
        sleep(1)
        app.photoMatchesDazz()
        attach("photo")
        heart.tap()
        XCTAssertTrue(until(within: 3) { heart.isSelected }, "the heart marks it a favourite")
        roll.swipeLeft()
        XCTAssertTrue(until(within: 5) { tag().hasPrefix("Mono 400 ") }, "a swipe across shows the next photo")
        XCTAssertFalse(heart.isSelected, "the heart is the photo's own")
        heart.tap()
        XCTAssertTrue(until(within: 3) { heart.isSelected })
        sleep(1)
        attach("photo-favourite")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
        XCTAssertTrue(close.leaves(within: 5), "a swipe down closes the photo")
        XCTAssertTrue(album.appears(within: 5))

        app.terminate()
        app.launch()
        noAlert("at relaunch")
        XCTAssertTrue(shutter.appears(within: 10))
        last.tap()
        XCTAssertTrue(album.appears(within: 5))
        app.buttons["album filter"].tap()
        let favourites = app.buttons.matching(NSPredicate(format: "label == 'Favourites' AND identifier != 'album photo' AND identifier != 'album filter'")).firstMatch
        XCTAssertTrue(favourites.appears(within: 5), "the menu offers Favourites, the hearts kept when the app opens again")
        attach("album-menu")
        favourites.tap()
        XCTAssertTrue(until(within: 5) { photos.count == 2 }, "Favourites shows only the hearted photos")
        XCTAssertEqual(photos.firstMatch.label, "Square 120")
        sleep(1)
        attach("album-favourites")
        photos.firstMatch.tap()
        XCTAssertTrue(close.appears(within: 5))
        XCTAssertTrue(heart.isSelected, "the heart stays with the photo")
        heart.tap()
        XCTAssertTrue(until(within: 3) { !heart.isSelected }, "a second tap takes the heart off")
        XCTAssertTrue(tag().hasPrefix("Square 120 ") && app.buttons["Delete"].exists, "the photo stays in view, though Favourites no longer holds it")
        sleep(1)
        attach("photo-unhearted")
        roll.swipeLeft()
        XCTAssertTrue(until(within: 5) { tag().hasPrefix("Mono 400 ") }, "a swipe still reaches the other favourite")
        XCTAssertTrue(heart.isSelected)
        app.buttons["Share"].tap()
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.appears(within: 10), "Share opens the system share sheet")
        attach("photo-share")
        if let shut = ["Close", "Cancel"].map({ sheet.buttons[$0] }).first(where: { $0.exists }) {
            shut.tap()
        } else if app.otherElements["PopoverDismissRegion"].exists {
            app.otherElements["PopoverDismissRegion"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        }
        XCTAssertTrue(sheet.leaves(within: 5), "the share sheet closes, nothing sent")

        func delete(_ name: String) {
            XCTAssertTrue(tag().hasPrefix(name + " "), "Delete takes the walk's own \(name), never another photo")
            app.buttons["Delete"].tap()
            let ask = app.alerts.firstMatch
            XCTAssertTrue(ask.appears(within: 5), "Delete asks first")
            XCTAssertFalse(ask.staticTexts.containing(NSPredicate(format: "label CONTAINS 'photo library'")).firstMatch.exists,
                           "with the library off, it doesn't speak of the library")
            if name == "Mono 400" { attach("photo-delete") }
            ask.buttons["Delete"].tap()
            XCTAssertTrue(ask.leaves(within: 5))
        }
        delete("Mono 400")
        XCTAssertTrue(until(within: 5) { tag().hasPrefix("Square 120 ") }, "the other of the photos it opened over shows in its place")
        sleep(1)
        attach("photo-after-delete")
        delete("Square 120")
        XCTAssertTrue(close.leaves(within: 5), "deleting the last photo shown closes it")
        XCTAssertTrue(album.appears(within: 5))
        XCTAssertTrue(until(within: 5) { photos.firstMatch.label == "Disposable" }, "with no favourite left, the album shows all its photos")
        photos.firstMatch.tap()
        XCTAssertTrue(close.appears(within: 5))
        delete("Disposable")
        if before == 0 {
            XCTAssertTrue(close.leaves(within: 5), "deleting the last photo closes it")
        } else {
            XCTAssertTrue(close.appears(within: 5))
            close.tap()
            XCTAssertTrue(close.leaves(within: 5))
        }
        XCTAssertTrue(album.appears(within: 5))
        XCTAssertTrue(until(within: 5) { photos.count == before }, "the walk's own photos are gone, the others left")
        app.buttons["album camera"].tap()
        XCTAssertTrue(album.leaves(within: 5), "the camera button goes back to the camera")
        #endif
    }

    func testMore() throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("the level reads the test iPhone's own motion")
        #else
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-skipOnboarding", "-library", "NO"]
        app.launch()
        noAlert("at launch")
        app.walkMore(attach)
        noAlert("after the level read the phone's motion")
        #endif
    }

    private func attach(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func noAlert(_ when: String) {
        let alert = springboard.alerts.firstMatch
        if alert.appears(within: 2) {
            attach("alert-\(when)")
            let label = alert.label
            let buttons = alert.buttons.allElementsBoundByIndex
            let names = buttons.map(\.label)
            if label.contains("Halvi") { buttons.first { $0.label.hasPrefix("Allow") || $0.label == "OK" }?.tap() }
            XCTFail("an alert showed \(when): \(label), its buttons \(names)")
        }
    }
}
