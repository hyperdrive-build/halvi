// Waits that look at once. Quirk: XCTest's own waits (waitForExistence, waitForNonExistence, wait(for:toEqual:timeout:))
// first look a second after they are called, even when the element is already there. Quirk: an element is in the tree
// before the screen has finished moving (an app zooming open, a system alert coming up), and a tap or swipe sent then
// lands somewhere else or is lost, which XCTest's wait for idle doesn't cover; so a wait ends only once the screen has
// stopped moving, a second at most. When the screen is still moving, appears looks only at the element's own place from
// then on, so what moves elsewhere (a viewfinder, a running timer) doesn't hold it up. Quirk: reading an element's frame
// can wait for the app to go idle, seconds right after a tap, so it is read only once the screen is seen moving, and
// leaves never reads the frame of what is leaving.
import XCTest

func until(within timeout: TimeInterval, _ done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while !done() {
        if Date() >= end { return false }
        Thread.sleep(forTimeInterval: 0.05)
    }
    return true
}

extension XCUIElement {
    func appears(within timeout: TimeInterval) -> Bool {
        guard until(within: timeout, { exists }) else { return false }
        settle { self.exists ? self.frame : .null }
        return true
    }

    func leaves(within timeout: TimeInterval) -> Bool {
        guard until(within: timeout, { !exists }) else { return false }
        settle(nil)
        return true
    }

    private func settle(_ place: (() -> CGRect)?) {
        var place = place, area = CGRect.null
        var last = XCUIScreen.main.screenshot().pngRepresentation
        let end = Date().addingTimeInterval(1)
        while Date() < end {
            Thread.sleep(forTimeInterval: 0.05)
            let screen = XCUIScreen.main.screenshot()
            var now = look(screen, area)
            if now == last { return }
            if let find = place {
                place = nil
                area = find()
                now = look(screen, area)
            }
            last = now
        }
    }

    private func look(_ screen: XCUIScreenshot, _ area: CGRect) -> Data {
        let part = area.intersection(CGRect(origin: .zero, size: screen.image.size))
        guard !part.isNull, part.width >= 1, part.height >= 1 else { return screen.pngRepresentation }
        let format = UIGraphicsImageRendererFormat()
        format.scale = screen.image.scale
        return UIGraphicsImageRenderer(bounds: part, format: format).pngData { _ in screen.image.draw(at: .zero) }
    }
}
