// The cameras' samples and list, walked as Paul meets them and measured against Dazz Cam's frames
// (questions/pics/samples, 500 × 1080): with the strip of cameras open, SAMPLE at the card's foot shows the camera in
// use's three sample photos, and the close or TRY goes back to the camera; the list button beside it shows all eleven as
// cards under their film, and a card picks its camera and goes back, its camera in the strip's middle, Instant's tall
// prints scrolling clear of TRY. It starts and ends with the strip open.
import XCTest

extension XCUIApplication {
    @MainActor func samplesAndList(shot: (String) -> Void, file: StaticString = #filePath, line: UInt = #line) {
        let inUse = otherElements["viewfinder"].value as? String ?? ""
        let close = scrollViews["camera strip"], sample = buttons["Samples"]
        XCTAssertTrue(close.exists, "the strip of cameras is open", file: file, line: line)
        let screen = windows.firstMatch.frame, card = otherElements["viewfinder"].frame
        XCTAssertTrue(sample.exists && buttons["List"].exists, "SAMPLE and the list button show with the strip", file: file, line: line)
        XCTAssertTrue(sample.frame.maxY <= card.maxY && sample.frame.maxY > card.maxY - 60 && sample.frame.maxX < buttons["List"].frame.minX
                      && buttons["List"].frame.maxX > screen.width * 0.85,
                      "on the card's foot at the right, the list button last, as Dazz's sit above its cameras at the right: \(sample.frame), \(buttons["List"].frame)", file: file, line: line)

        sample.tap()
        let closeSamples = buttons["Close samples"]
        XCTAssertTrue(closeSamples.appears(within: 5), "SAMPLE opens the samples", file: file, line: line)
        let photos = images.matching(identifier: "sample")
        XCTAssertTrue(until(within: 3) { photos.count == 3 }, "three sample photos of \(inUse): \(photos.count)", file: file, line: line)
        XCTAssertTrue(until(within: 3) { abs(photos.firstMatch.frame.minY / windows.firstMatch.frame.height - 90.0 / 1080) < 0.02 },
                      "the samples have slid up into place", file: file, line: line)
        sitsAsDazz("the first sample", photos.firstMatch, x: 250, y: nil, d: 438, top: 90, file: file, line: line)
        let gap = photos.element(boundBy: 1).frame.minY - photos.element(boundBy: 0).frame.maxY
        XCTAssertTrue(abs(gap / windows.firstMatch.frame.height - 8.0 / 1080) < 0.005, "a thin gap between samples, as Dazz's 8 of 1080: \(gap) pt", file: file, line: line)
        sitsAsDazz("TRY", buttons["Try"], x: 250, y: 906, d: 97, file: file, line: line)
        sitsAsDazz("the samples' close", closeSamples, x: 447, y: 906, file: file, line: line)
        shot("samples")

        closeSamples.tap()
        XCTAssertTrue(closeSamples.leaves(within: 5), "the close puts the samples away", file: file, line: line)
        XCTAssertTrue(close.exists && sample.exists, "back to the camera, the strip still open", file: file, line: line)
        sample.tap()
        XCTAssertTrue(buttons["Try"].appears(within: 5), file: file, line: line)
        buttons["Try"].tap()
        XCTAssertTrue(buttons["Try"].leaves(within: 5) && close.exists, "TRY goes back to the camera", file: file, line: line)
        XCTAssertEqual(otherElements["viewfinder"].value as? String, inUse, "with the camera whose samples they were", file: file, line: line)

        buttons["List"].tap()
        let closeList = buttons["Close list"]
        XCTAssertTrue(closeList.appears(within: 5), "the list button opens the list", file: file, line: line)
        XCTAssertTrue(staticTexts["35MM FILM"].exists, "35MM FILM heads its cameras", file: file, line: line)
        XCTAssertTrue(buttons["card-compact"].exists && buttons["card-disposable"].exists, "the top visual cards show", file: file, line: line)
        sitsAsDazz("the list's corner button, where the camera in use is", closeList, x: nil, y: 954, file: file, line: line)
        shot("list")

        // Star a favourite look and confirm FAVOURITES section appears, then unstar cleanly
        buttons["star-compact"].tap()
        XCTAssertTrue(staticTexts["FAVOURITES"].appears(within: 3), "starring a look shows FAVOURITES at the top", file: file, line: line)
        XCTAssertTrue(buttons["fav-card-compact"].exists, "the starred look shows under FAVOURITES", file: file, line: line)
        shot("list-favourites")
        buttons["fav-star-compact"].tap()
        XCTAssertTrue(staticTexts["FAVOURITES"].leaves(within: 3), "unstarring removes FAVOURITES", file: file, line: line)

        let list = scrollViews.containing(.button, identifier: "card-compact").firstMatch
        var seen = Set<String>()
        for _ in 0..<8 {
            for card in buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).allElementsBoundByIndex where card.isHittable { seen.insert(card.identifier) }
            if seen.count == 11 { break }
            list.swipeUp()
        }
        XCTAssertEqual(seen.count, 11, "all eleven cameras are in the list: \(seen.sorted())", file: file, line: line)
        for heading in ["120 FILM", "INSTANT", "DIGITAL"] { XCTAssertTrue(staticTexts[heading].exists, "\(heading) heads its cameras", file: file, line: line) }
        shot("list-end")

        let pick = buttons["card-instant"]
        for _ in 0..<4 where !pick.isHittable { list.swipeDown() }
        XCTAssertTrue(pick.isHittable, "Instant's card is in view", file: file, line: line)
        pick.tap()
        XCTAssertTrue(closeList.leaves(within: 5), "a card goes back to the camera", file: file, line: line)
        XCTAssertTrue(until(within: 5) { otherElements["viewfinder"].value as? String == "instant" }, "having picked its camera", file: file, line: line)
        XCTAssertTrue(close.appears(within: 5) && descendants(matching: .any)["camera-instant"].isSelected, "in the strip's middle", file: file, line: line)

        sample.tap()
        XCTAssertTrue(closeSamples.appears(within: 5) && until(within: 3) { photos.count == 3 }, "Instant's three samples", file: file, line: line)
        let foot = photos.element(boundBy: 2)
        scrollViews.containing(.image, identifier: "sample").firstMatch.swipeUp()
        XCTAssertTrue(until(within: 3) { foot.frame.maxY < buttons["Try"].frame.minY }, "the last print scrolls clear of TRY", file: file, line: line)
        shot("samples-instant")
        closeSamples.tap()
        XCTAssertTrue(closeSamples.leaves(within: 5), file: file, line: line)

        buttons["List"].tap()
        XCTAssertTrue(closeList.appears(within: 5), file: file, line: line)
        closeList.tap()
        XCTAssertTrue(closeList.leaves(within: 5) && close.appears(within: 5), "the corner button goes back to the camera", file: file, line: line)
    }
}
