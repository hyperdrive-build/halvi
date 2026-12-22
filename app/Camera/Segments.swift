import CoreGraphics
import CoreImage

/// Our own seven-segment digits, as a camera's date back drew them.
nonisolated enum Segments {
    static let lit: [Character: String] = [
        "0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc", "5": "afgcd", "6": "afgedc",
        "7": "abc", "8": "abcdefg", "9": "abcdfg", "A": "abcefg",
    ]

    static func image(_ text: String, height h: Double, colour: CGColor, outlineAlpha: Double = 0.62) -> CIImage {
        guard !text.isEmpty, h > 0.5, h.isFinite else { return CIImage.empty() }
        let w = h * 0.54, t = h * 0.145, gap = h * 0.30, slant = 0.1
        let advance = { (c: Character) -> Double in c == "’" ? h * 0.24 : c == "/" ? h * 0.48 : w }
        let total = max(1.0, text.reduce(0) { $0 + advance($1) + gap } - gap + h * slant + t)
        let pad = max(4.0, h * 0.22)
        let widthPx = max(1, Int(ceil(total + pad * 2)))
        let heightPx = max(1, Int(ceil(h + t + pad * 2)))
        guard let cg = CGContext(data: nil, width: widthPx, height: heightPx, bitsPerComponent: 8,
                                 bytesPerRow: 0, space: Darkroom.srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return CIImage.empty()
        }
        cg.translateBy(x: pad + t / 2, y: pad + t / 2)
        cg.concatenate(CGAffineTransform(a: 1, b: 0, c: slant, d: 1, tx: 0, ty: 0))
        cg.setLineJoin(.round)
        cg.setLineCap(.round)

        let drawAll = { (isOutline: Bool) in
            var x = 0.0
            for c in text {
                if let segs = lit[c] {
                    for s in segs { cg.addPath(segment(s, x: x, w: w, h: h, t: t)) }
                    if isOutline {
                        cg.setLineWidth(t * 0.85)
                        cg.strokePath()
                    } else {
                        cg.fillPath()
                    }
                } else if c == "’" {
                    cg.setLineWidth(isOutline ? t * 1.75 : t * 0.95)
                    cg.move(to: CGPoint(x: x + h * 0.1, y: h * 0.98))
                    cg.addLine(to: CGPoint(x: x + h * 0.02, y: h * 0.72))
                    cg.strokePath()
                } else if c == "/" {
                    cg.setLineWidth(isOutline ? t * 1.75 : t * 0.95)
                    cg.move(to: CGPoint(x: x, y: 0))
                    cg.addLine(to: CGPoint(x: x + h * 0.42, y: h))
                    cg.strokePath()
                }
                x += advance(c) + gap
            }
        }

        // Crisp dark optical halo beneath the glowing quartz segments keeps every digit & slash legible over white shirts and road stripes.
        if outlineAlpha > 0.01 {
            cg.setStrokeColor(CGColor(srgbRed: 0.06, green: 0.02, blue: 0.0, alpha: outlineAlpha))
            drawAll(true)
        }
        cg.setFillColor(colour)
        cg.setStrokeColor(colour)
        drawAll(false)
        guard let img = cg.makeImage() else { return CIImage.empty() }
        return CIImage(cgImage: img)
    }

    static func segment(_ s: Character, x: Double, w: Double, h: Double, t: Double) -> CGPath {
        let m = h / 2, g = t * 0.18
        func across(_ y: Double) -> CGPath {
            let p = CGMutablePath(); let x0 = x + g, x1 = x + w - g
            p.addLines(between: [CGPoint(x: x0, y: y), CGPoint(x: x0 + t / 2, y: y + t / 2), CGPoint(x: x1 - t / 2, y: y + t / 2),
                                 CGPoint(x: x1, y: y), CGPoint(x: x1 - t / 2, y: y - t / 2), CGPoint(x: x0 + t / 2, y: y - t / 2)])
            p.closeSubpath(); return p
        }
        func down(_ px: Double, _ y0: Double, _ y1: Double) -> CGPath {
            let p = CGMutablePath(); let a = y0 + g, b = y1 - g
            p.addLines(between: [CGPoint(x: px, y: a), CGPoint(x: px + t / 2, y: a + t / 2), CGPoint(x: px + t / 2, y: b - t / 2),
                                 CGPoint(x: px, y: b), CGPoint(x: px - t / 2, y: b - t / 2), CGPoint(x: px - t / 2, y: a + t / 2)])
            p.closeSubpath(); return p
        }
        switch s {
        case "a": return across(h)
        case "g": return across(m)
        case "d": return across(0)
        case "b": return down(x + w, m, h)
        case "c": return down(x + w, 0, m)
        case "e": return down(x, 0, m)
        default: return down(x, m, h)
        }
    }
}
