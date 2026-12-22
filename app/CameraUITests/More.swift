// The camera's … menu walked as Paul meets it, on the Simulator and on the test iPhone alike: it opens with Assistive
// grid, Level and Zoom Mode, stays open while each is tapped, and each shows on the card; all three are off at the end.
// It walks Disposable at 35 mm, whose frame is smaller than the card, so filling the card shows: a square camera, or 24 mm,
// left by an earlier walk already spans the card's width (build 5 on the test iPhone 12, after testAlbum's Square 120).
import XCTest

extension XCUIApplication {
    @MainActor func walkMore(_ shot: (String) -> Void, file: StaticString = #filePath, line: UInt = #line) {
        pickCamera("compact", file: file, line: line)
        pickFocal(35, file: file, line: line)
        let more = buttons["More"]
        let gridRow = buttons["Assistive grid"], levelRow = buttons["Level"]
        let zoomRow = buttons.matching(NSPredicate(format: "label BEGINSWITH 'Zoom Mode'")).firstMatch
        let grid = descendants(matching: .any)["card grid"], level = descendants(matching: .any)["card level"]
        let frame = descendants(matching: .any)["card frame"]
        let says = { (mode: String) in
            zoomRow.label.contains(mode) || (zoomRow.value as? String)?.contains(mode) == true
                || zoomRow.identifier == (mode == "Frame Mode" ? "rectangle.portrait.center.inset.filled" : "rectangle.portrait.arrowtriangle.2.outward")
                || self.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", mode)).firstMatch.exists
        }
        let row = { "\(zoomRow.label), value \(String(describing: zoomRow.value)); \(zoomRow.debugDescription.prefix(600))" }
        XCTAssertTrue(more.appears(within: 10), "the … shows at the card's top right", file: file, line: line)
        if grid.exists || level.exists || !frame.exists {
            more.tap()
            XCTAssertTrue(gridRow.appears(within: 5), file: file, line: line)
            if grid.exists { gridRow.tap() }
            if level.exists { levelRow.tap() }
            if !frame.exists { zoomRow.tap() }
            coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.07)).tap()
            XCTAssertTrue(gridRow.leaves(within: 5), "a walk before left them on, each kept across launches: now off", file: file, line: line)
        }
        XCTAssertTrue(frame.exists && !grid.exists && !level.exists, "the frame shows, the grid and level are off", file: file, line: line)
        more.tap()
        XCTAssertTrue(gridRow.appears(within: 5), "the … opens its menu", file: file, line: line)
        XCTAssertTrue(levelRow.exists && zoomRow.exists, "the menu holds Assistive grid, Level and Zoom Mode", file: file, line: line)
        XCTAssertTrue(says("Frame Mode"), "Zoom Mode says the frame shows: \(row())", file: file, line: line)
        shot("more-menu")
        gridRow.tap()
        XCTAssertTrue(grid.appears(within: 3), "Assistive grid lays thirds over the frame", file: file, line: line)
        XCTAssertTrue(levelRow.exists, "the menu stays open", file: file, line: line)
        let framed = grid.frame
        levelRow.tap()
        XCTAssertTrue(level.appears(within: 3), "Level draws the level on the card", file: file, line: line)
        XCTAssertTrue(zoomRow.exists, "the menu stays open", file: file, line: line)
        print("walkMore: the level reads \(level.value ?? "nothing")")
        shot("more-grid-level")
        zoomRow.tap()
        XCTAssertTrue(frame.leaves(within: 3), "Zoom Mode takes the frame away", file: file, line: line)
        XCTAssertTrue(until(within: 3) { says("Full Screen Mode") }, "Zoom Mode says the photo fills the card: \(row())", file: file, line: line)
        shot("more-full-screen-menu")
        coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.07)).tap()
        XCTAssertTrue(gridRow.leaves(within: 5), "a tap outside closes the menu", file: file, line: line)
        XCTAssertTrue(until(within: 3) { grid.frame.width > framed.width + 1 || grid.frame.height > framed.height + 1 },
                      "the photo fills the card, its grid larger than the frame's: \(grid.frame) after \(framed)", file: file, line: line)
        XCTAssertFalse(staticTexts["focal length"].exists && staticTexts["focal length"].isHittable, "the focal length over the frame goes with it", file: file, line: line)
        shot("more-full-screen")
        more.tap()
        XCTAssertTrue(zoomRow.appears(within: 5), file: file, line: line)
        zoomRow.tap()
        XCTAssertTrue(frame.appears(within: 3), "Zoom Mode brings the frame back", file: file, line: line)
        XCTAssertTrue(until(within: 3) { abs(grid.frame.width - framed.width) < 1 }, "the grid is the frame's again", file: file, line: line)
        coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.07)).tap()
        XCTAssertTrue(gridRow.leaves(within: 5), file: file, line: line)
        shot("more-frame-mode")
        more.tap()
        XCTAssertTrue(gridRow.appears(within: 5), file: file, line: line)
        gridRow.tap()
        XCTAssertTrue(grid.leaves(within: 3), "a second tap takes the grid off", file: file, line: line)
        levelRow.tap()
        XCTAssertTrue(level.leaves(within: 3), "a second tap takes the level off", file: file, line: line)
        shot("more-off")
        coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.07)).tap()
        XCTAssertTrue(gridRow.leaves(within: 5), file: file, line: line)
        pickFocal(24, file: file, line: line)
    }
}
