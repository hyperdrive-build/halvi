// Picking a camera as Paul does: the camera in use, under the screen's right, opens the strip of cameras in the tools'
// place; a camera off the strip's edge is swiped into view (the look changing on the card as the strip moves); a tap
// brings it to the middle and picks it, and the camera in use closes the strip. And the one-photo view measured against
// Dazz Cam's.
import XCTest

extension XCUIApplication {
    @MainActor func pickCamera(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        buttons["Camera"].tap()
        let strip = scrollViews["camera strip"]
        XCTAssertTrue(strip.appears(within: 5), "the camera in use opens the strip of cameras", file: file, line: line)
        let camera = buttons["camera-\(id)"]
        XCTAssertTrue(camera.exists, "\(id) is in the strip", file: file, line: line)
        let inView = { strip.frame.insetBy(dx: 40, dy: 0).contains(CGPoint(x: camera.frame.midX, y: strip.frame.midY)) }
        for _ in 0..<4 where !inView() {
            if camera.frame.midX < strip.frame.midX { strip.swipeRight() } else { strip.swipeLeft() }
            _ = camera.appears(within: 1)
        }
        XCTAssertTrue(inView(), "\(id) comes into view along the strip", file: file, line: line)
        camera.tap()
        XCTAssertTrue(until(within: 5) { otherElements["viewfinder"].value as? String == id }, "\(id) is picked", file: file, line: line)
        XCTAssertTrue(until(within: 3) { camera.isSelected && abs(camera.frame.midX - strip.frame.midX) < 4 }, "in the strip's middle", file: file, line: line)
        buttons["Camera"].tap()
        XCTAssertTrue(strip.leaves(within: 5), "the camera in use closes the strip", file: file, line: line)
    }

    @MainActor func pickFocal(_ mm: Int, file: StaticString = #filePath, line: UInt = #line) {
        if buttons["Camera tools"].value as? String == "Collapsed" { buttons["Camera tools"].tap() }
        buttons["Focal length"].tap()
        let preset = buttons["focal-\(mm)"]
        XCTAssertTrue(preset.appears(within: 5), "\(mm) mm is offered", file: file, line: line)
        preset.tap()
        XCTAssertTrue(until(within: 3) { staticTexts["focal length"].label == "\(mm)mm" }, "\(mm) mm is picked", file: file, line: line)
        buttons["Focal length"].tap()
        XCTAssertTrue(preset.leaves(within: 3), "the focal lengths close", file: file, line: line)
    }

    @MainActor func sitsAsDazz(_ what: String, _ e: XCUIElement, x: Double?, y: Double?, d: Double? = nil, right: Double? = nil,
                               left: Double? = nil, top: Double? = nil, height: Double? = nil, file: StaticString = #filePath, line: UInt = #line) {
        let screen = windows.firstMatch.frame
        XCTAssertTrue(e.exists, "\(what) shows", file: file, line: line)
        let f = e.frame
        var off: [String] = []
        if let x, abs(f.midX / screen.width - x / 500) > 0.02 { off.append("its middle across at \(Int(f.midX / screen.width * 500)) of 500, Dazz's \(x)") }
        if let y, abs(f.midY / screen.height - y / 1080) > 0.02 { off.append("its middle down at \(Int(f.midY / screen.height * 1080)) of 1080, Dazz's \(y)") }
        if let d, abs(f.width / screen.width - d / 500) > 0.02 { off.append("\(Int(f.width / screen.width * 500)) across of 500, Dazz's \(d)") }
        if let right, abs(f.maxX / screen.width - right / 500) > 0.02 { off.append("its right edge at \(Int(f.maxX / screen.width * 500)) of 500, Dazz's \(right)") }
        if let left, abs(f.minX / screen.width - left / 500) > 0.02 { off.append("its left edge at \(Int(f.minX / screen.width * 500)) of 500, Dazz's \(left)") }
        if let top, abs(f.minY / screen.height - top / 1080) > 0.02 { off.append("its top at \(Int(f.minY / screen.height * 1080)) of 1080, Dazz's \(top)") }
        if let height, abs(f.height / screen.height - height / 1080) > 0.02 { off.append("\(Int(f.height / screen.height * 1080)) high of 1080, Dazz's \(height)") }
        XCTAssertTrue(off.isEmpty, "\(what) sits as Dazz's does: \(off.joined(separator: "; "))", file: file, line: line)
    }

    @MainActor func photoMatchesDazz(file: StaticString = #filePath, line: UInt = #line) {
        let screen = windows.firstMatch.frame
        func near(_ what: String, _ e: XCUIElement, x: Double?, y: Double, d: Double? = nil, right: Double? = nil) {
            sitsAsDazz(what, e, x: x, y: y, d: d, right: right, file: file, line: line)
        }
        near("the camera's tag", staticTexts["camera tag"], x: nil, y: 47, right: 469)
        near("Share", buttons["Share"], x: 71.5, y: 1005.5, d: 62)
        near("Try looks", buttons["Try looks"], x: 190.5, y: 1005.5, d: 62)
        near("the heart", buttons["Favourite"], x: 309.5, y: 1005.5, d: 62)
        near("Delete", buttons["Delete"], x: 428.5, y: 1005.5, d: 62)
        let photos = images.allElementsBoundByIndex.map(\.frame).filter { $0.minX > -screen.width / 2 && $0.maxX < screen.width * 1.5 }
        XCTAssertTrue(photos.contains { abs($0.width - screen.width) < 1 && $0.minX > -1 },
                      "the photo spans the screen's whole width: \(photos)", file: file, line: line)
    }
}
