import SwiftUI
import UIKit

/// A camera on the shelf, rendered as studio-lit photorealistic hardware (with a machined vector fallback).
struct CameraBody: View {
    let kind: Look.Kind

    private static let cache: [Look.Kind: UIImage] = {
        var map: [Look.Kind: UIImage] = [:]
        for k in [Look.Kind.compact, .disposable, .twinLens, .slr, .cine, .digicam, .halfFrame, .instant, .rangefinder, .toy, .expired] {
            if let path = Bundle.main.path(forResource: "cam-\(k.assetKey)", ofType: "heic"),
               let img = UIImage(contentsOfFile: path) {
                map[k] = img
            }
        }
        return map
    }()

    var body: some View {
        if let photo = Self.cache[kind] {
            Image(uiImage: photo)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .blendMode(.lighten)
        } else {
            Canvas { ctx, size in
                let s = min(size.width / 100, size.height / 70)
                ctx.translateBy(x: (size.width - 100 * s) / 2, y: (size.height - 70 * s) / 2)
                ctx.scaleBy(x: s, y: s)
                CameraBody.draw(kind, &ctx)
            }
        }
    }

    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
    static func gray(_ v: Double) -> Color { rgb(v, v, v) }

    /// A material, as its tones from the lit top edge down.
    typealias Finish = [Color]
    static let obsidian: Finish = [gray(0.25), gray(0.15), gray(0.12), gray(0.09)]
    static let graphite: Finish = [gray(0.36), gray(0.24), gray(0.2), gray(0.14)]
    static let leather: Finish = [gray(0.15), gray(0.11), gray(0.09)]
    static let titanium: Finish = [rgb(0.8, 0.79, 0.76), rgb(0.6, 0.59, 0.57), rgb(0.69, 0.68, 0.65), rgb(0.46, 0.45, 0.43)]
    static let silver: Finish = [gray(0.95), gray(0.73), gray(0.85), gray(0.56)]
    static let brass: Finish = [rgb(0.84, 0.69, 0.45), rgb(0.6, 0.46, 0.27), rgb(0.7, 0.55, 0.33), rgb(0.4, 0.29, 0.16)]
    static let anodized: Finish = [gray(0.42), gray(0.16), gray(0.26), gray(0.08)]
    static let frost: Finish = [rgb(0.96, 0.95, 0.92), rgb(0.74, 0.74, 0.71)]

    static let sapphire = rgb(0.16, 0.27, 0.55), emerald = rgb(0.1, 0.38, 0.32), smoke = rgb(0.2, 0.22, 0.26)
    static let amber = rgb(1, 0.66, 0.24), ruby = rgb(1, 0.16, 0.14)

    static func shade(_ f: Finish, _ r: CGRect) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: f), startPoint: CGPoint(x: r.midX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.maxY))
    }

    /// The 1pt edge light: bright along the top, a whisper down the sides, a faint bounce underneath.
    static func rim(_ ctx: inout GraphicsContext, _ p: Path, _ r: CGRect, _ width: Double = 1.4) {
        let light = Gradient(stops: [.init(color: .white.opacity(0.6), location: 0), .init(color: .white.opacity(0.12), location: 0.3),
                                     .init(color: .white.opacity(0.06), location: 0.8), .init(color: .white.opacity(0.16), location: 1)])
        ctx.stroke(p, with: .linearGradient(light, startPoint: CGPoint(x: r.midX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.maxY)), lineWidth: width)
    }

    /// A machined part: one finish, lit rim.
    static func plate(_ ctx: inout GraphicsContext, _ r: CGRect, _ f: Finish, _ corner: Double = 2) {
        ctx.fill(Path(roundedRect: r, cornerRadius: corner), with: shade(f, r))
        rim(&ctx, Path(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: max(0, corner - 0.5)), r, 1)
    }

    /// A camera body: its base finish, plates banded across it (top y, height), each seam a recessed bevel, then the lit rim.
    static func shell(_ ctx: inout GraphicsContext, _ r: CGRect, _ corner: Double, _ base: Finish, _ bands: [(Double, Double, Finish)] = []) {
        let outline = Path(roundedRect: r, cornerRadius: corner)
        ctx.drawLayer { l in
            l.clip(to: outline)
            l.fill(outline, with: shade(base, r))
            for (y, h, f) in bands {
                let b = CGRect(x: r.minX, y: y, width: r.width, height: h)
                l.fill(Path(b), with: shade(f, b))
                for edge in [y, y + h] where edge > r.minY + 0.1 && edge < r.maxY - 0.1 {
                    l.fill(Path(CGRect(x: r.minX, y: edge - 0.35, width: r.width, height: 0.7)), with: .color(.black.opacity(0.6)))
                    l.fill(Path(CGRect(x: r.minX, y: edge + 0.35, width: r.width, height: 0.5)), with: .color(.white.opacity(0.12)))
                }
            }
        }
        rim(&ctx, Path(roundedRect: r.insetBy(dx: 0.7, dy: 0.7), cornerRadius: max(0, corner - 0.7)), r)
    }

    /// A recess cut into the body: shadowed top lip, lit bottom lip.
    static func recess(_ ctx: inout GraphicsContext, _ r: CGRect, _ corner: Double) {
        let lip = Gradient(colors: [.black.opacity(0.7), .white.opacity(0.22)])
        ctx.stroke(Path(roundedRect: r.insetBy(dx: -0.4, dy: -0.4), cornerRadius: corner + 0.4),
                   with: .linearGradient(lip, startPoint: CGPoint(x: r.midX, y: r.minY), endPoint: CGPoint(x: r.midX, y: r.maxY)), lineWidth: 0.8)
    }

    /// A precision lens: machined bezel, stepped barrel, coated glass, one curved highlight and a pinpoint glint.
    static func lens(_ ctx: inout GraphicsContext, _ x: Double, _ y: Double, _ r: Double, bezel: Finish = silver, tint: Color = sapphire) {
        func disc(_ k: Double) -> CGRect { CGRect(x: x - r * k, y: y - r * k, width: 2 * r * k, height: 2 * r * k) }
        ctx.fill(Path(ellipseIn: disc(1)), with: .linearGradient(Gradient(colors: bezel),
                                                                 startPoint: CGPoint(x: x - r * 0.5, y: y - r), endPoint: CGPoint(x: x + r * 0.5, y: y + r)))
        rim(&ctx, Path(ellipseIn: disc(1).insetBy(dx: 0.5, dy: 0.5)), disc(1), 1)
        ctx.fill(Path(ellipseIn: disc(0.8)), with: shade([gray(0.02), gray(0.08), gray(0.22)], disc(0.8)))
        ctx.stroke(Path(ellipseIn: disc(0.7)), with: .color(gray(0.34).opacity(0.6)), lineWidth: 0.5)
        let g = disc(0.6)
        ctx.fill(Path(ellipseIn: g), with: .radialGradient(Gradient(colors: [tint, tint.opacity(0.45), rgb(0.01, 0.012, 0.02)]),
                                                           center: CGPoint(x: x + r * 0.14, y: y + r * 0.18), startRadius: 0, endRadius: r * 0.66))
        ctx.stroke(Path(ellipseIn: disc(0.38)), with: .color(rgb(0.7, 0.5, 1).opacity(0.22)), lineWidth: 0.5)
        var arc = Path()
        arc.addArc(center: CGPoint(x: x, y: y), radius: r * 0.45, startAngle: .degrees(198), endAngle: .degrees(258), clockwise: false)
        ctx.stroke(arc, with: .color(.white.opacity(0.62)), style: StrokeStyle(lineWidth: max(0.7, r * 0.07), lineCap: .round))
        let t = max(0.5, r * 0.045)
        ctx.fill(Path(ellipseIn: CGRect(x: x + r * 0.24 - t, y: y + r * 0.22 - t, width: t * 2, height: t * 2)), with: .color(.white.opacity(0.5)))
    }

    /// A small dark optical window, set into the plate.
    static func window(_ ctx: inout GraphicsContext, _ r: CGRect) {
        ctx.fill(Path(roundedRect: r, cornerRadius: 1.2), with: shade([gray(0.01), rgb(0.1, 0.12, 0.16)], r))
        recess(&ctx, r, 1.2)
        ctx.fill(Path(CGRect(x: r.minX + r.width * 0.18, y: r.minY + 0.9, width: r.width * 0.28, height: 0.5)), with: .color(.white.opacity(0.4)))
    }

    /// A flash window: frosted Fresnel ribs behind a recessed lip.
    static func flash(_ ctx: inout GraphicsContext, _ r: CGRect, _ f: Finish = frost) {
        ctx.fill(Path(roundedRect: r, cornerRadius: 1.2), with: shade(f, r))
        var x = r.minX + 1.6
        while x < r.maxX - 1 {
            ctx.fill(Path(CGRect(x: x, y: r.minY + 0.8, width: 0.4, height: r.height - 1.6)), with: .color(.black.opacity(0.12)))
            x += 1.6
        }
        recess(&ctx, r, 1.2)
    }

    /// A lamp or dot: a soft glow, its core, a pin of light.
    static func led(_ ctx: inout GraphicsContext, _ x: Double, _ y: Double, _ r: Double, _ c: Color) {
        ctx.fill(Path(ellipseIn: CGRect(x: x - r * 2.6, y: y - r * 2.6, width: r * 5.2, height: r * 5.2)),
                 with: .radialGradient(Gradient(colors: [c.opacity(0.45), c.opacity(0)]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r * 2.6))
        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(c))
        ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.5, y: y - r * 0.6, width: r * 0.6, height: r * 0.6)), with: .color(.white.opacity(0.7)))
    }

    /// Knurled grip lines across a dial or wheel.
    static func knurl(_ ctx: inout GraphicsContext, _ r: CGRect, vertical: Bool = true) {
        var v = (vertical ? r.minX : r.minY) + 1.4
        while v < (vertical ? r.maxX : r.maxY) - 1 {
            let line = vertical ? CGRect(x: v, y: r.minY + 0.8, width: 0.5, height: r.height - 1.6) : CGRect(x: r.minX + 0.8, y: v, width: r.width - 1.6, height: 0.5)
            ctx.fill(Path(line), with: .color(.black.opacity(0.4)))
            v += 1.4
        }
    }

    static func draw(_ kind: Look.Kind, _ ctx: inout GraphicsContext) {
        switch kind {
        case .compact:
            plate(&ctx, CGRect(x: 68, y: 12.5, width: 13, height: 5), titanium, 1.5)
            shell(&ctx, CGRect(x: 6, y: 16, width: 88, height: 44), 13, obsidian, [(16, 6, titanium)])
            ctx.fill(Path(CGRect(x: 24, y: 24, width: 0.7, height: 34)), with: .color(.black.opacity(0.6)))
            ctx.fill(Path(CGRect(x: 24.7, y: 24, width: 0.5, height: 34)), with: .color(.white.opacity(0.1)))
            flash(&ctx, CGRect(x: 30, y: 26, width: 20, height: 4.5))
            window(&ctx, CGRect(x: 12, y: 26, width: 8, height: 6))
            lens(&ctx, 66, 40, 15, bezel: titanium)
            led(&ctx, 15, 50, 1.3, amber)
        case .disposable:
            plate(&ctx, CGRect(x: 68, y: 9, width: 18, height: 8), anodized, 1.5)
            knurl(&ctx, CGRect(x: 68, y: 9, width: 18, height: 8))
            plate(&ctx, CGRect(x: 15, y: 12.5, width: 10, height: 4.5), graphite, 1.5)
            let olive: Finish = [rgb(0.3, 0.32, 0.26), rgb(0.19, 0.2, 0.16), rgb(0.15, 0.16, 0.13), rgb(0.1, 0.11, 0.09)]
            let kodak: Finish = [rgb(0.98, 0.72, 0.3), rgb(0.8, 0.52, 0.16)]
            shell(&ctx, CGRect(x: 8, y: 16, width: 84, height: 44), 4, olive, [(48, 3.5, kodak)])
            flash(&ctx, CGRect(x: 60, y: 21, width: 24, height: 11))
            window(&ctx, CGRect(x: 15, y: 22, width: 10, height: 7))
            lens(&ctx, 40, 37, 10, bezel: graphite, tint: emerald)
        case .twinLens:
            plate(&ctx, CGRect(x: 19, y: 24, width: 10, height: 15), silver, 3)
            knurl(&ctx, CGRect(x: 19, y: 24, width: 10, height: 15), vertical: false)
            plate(&ctx, CGRect(x: 27, y: 3, width: 46, height: 7), silver, 2)
            ctx.fill(Path(CGRect(x: 29, y: 6, width: 42, height: 0.8)), with: .color(.black.opacity(0.45)))
            shell(&ctx, CGRect(x: 28, y: 9, width: 44, height: 57), 4, leather, [(9, 4, silver), (33, 4, silver)])
            lens(&ctx, 50, 22.5, 9, bezel: anodized, tint: emerald)
            lens(&ctx, 50, 50, 12, bezel: anodized)
        case .slr:
            plate(&ctx, CGRect(x: 12, y: 15, width: 12, height: 6), titanium, 1.5)
            plate(&ctx, CGRect(x: 72, y: 14.5, width: 14, height: 6.5), titanium, 1.5)
            knurl(&ctx, CGRect(x: 72, y: 14.5, width: 14, height: 6.5))
            var prism = Path()
            prism.move(to: CGPoint(x: 34, y: 21)); prism.addLine(to: CGPoint(x: 42, y: 6))
            prism.addLine(to: CGPoint(x: 58, y: 6)); prism.addLine(to: CGPoint(x: 66, y: 21)); prism.closeSubpath()
            ctx.fill(prism, with: shade(titanium, CGRect(x: 34, y: 6, width: 32, height: 15)))
            ctx.fill(Path(CGRect(x: 43, y: 12, width: 14, height: 3.5)), with: shade(leather, CGRect(x: 43, y: 12, width: 14, height: 3.5)))
            rim(&ctx, prism, CGRect(x: 34, y: 6, width: 32, height: 15), 1.2)
            shell(&ctx, CGRect(x: 6, y: 20, width: 88, height: 40), 4, leather, [(20, 9, titanium), (56, 4, titanium)])
            lens(&ctx, 50, 42, 17, bezel: anodized, tint: emerald)
        case .cine:
            plate(&ctx, CGRect(x: 52, y: 4.5, width: 12, height: 3.5), silver, 0.8)
            plate(&ctx, CGRect(x: 32, y: 11, width: 6, height: 11), graphite, 1)
            plate(&ctx, CGRect(x: 78, y: 11, width: 6, height: 11), graphite, 1)
            plate(&ctx, CGRect(x: 28, y: 7.5, width: 60, height: 5.5), graphite, 2.5)
            shell(&ctx, CGRect(x: 24, y: 20, width: 68, height: 42), 5, graphite)
            for i in 0..<4 {
                let slat = CGRect(x: 66, y: 40 + Double(i) * 4, width: 20, height: 1.6)
                ctx.fill(Path(roundedRect: slat, cornerRadius: 0.8), with: .color(.black.opacity(0.7)))
                recess(&ctx, slat, 0.8)
            }
            led(&ctx, 86, 26, 1.4, ruby)
            shell(&ctx, CGRect(x: 6, y: 16, width: 54, height: 50), 4, obsidian)
            let mouth = CGRect(x: 11, y: 21, width: 44, height: 40)
            ctx.fill(Path(roundedRect: mouth, cornerRadius: 2), with: shade([gray(0.01), gray(0.06), gray(0.12)], mouth))
            recess(&ctx, mouth, 2)
            lens(&ctx, 33, 41, 17, bezel: anodized)
            ctx.stroke(Path(ellipseIn: CGRect(x: 17.7, y: 25.7, width: 30.6, height: 30.6)), with: .color(.black.opacity(0.55)),
                       style: StrokeStyle(lineWidth: 1.6, dash: [0.6, 0.9]))
            ctx.fill(Path(roundedRect: CGRect(x: 32.4, y: 24.4, width: 1.2, height: 3.2), cornerRadius: 0.6), with: .color(amber))
        case .digicam:
            shell(&ctx, CGRect(x: 12, y: 18, width: 76, height: 40), 9, silver, [(50, 8, [gray(0.7), gray(0.5)])])
            flash(&ctx, CGRect(x: 20, y: 24, width: 15, height: 6))
            window(&ctx, CGRect(x: 39, y: 24.5, width: 7, height: 5))
            ctx.fill(Path(ellipseIn: CGRect(x: 52, y: 20, width: 28, height: 28)), with: .linearGradient(Gradient(colors: [gray(0.98), gray(0.6), gray(0.88), gray(0.45)]),
                                                                                                        startPoint: CGPoint(x: 59, y: 20), endPoint: CGPoint(x: 73, y: 48)))
            recess(&ctx, CGRect(x: 52, y: 20, width: 28, height: 28), 14)
            lens(&ctx, 66, 34, 11, tint: sapphire)
            led(&ctx, 22, 44, 1.2, rgb(0.35, 0.6, 1))
        case .halfFrame:
            plate(&ctx, CGRect(x: 70, y: 11.5, width: 12, height: 5), silver, 1.5)
            knurl(&ctx, CGRect(x: 70, y: 11.5, width: 12, height: 5))
            shell(&ctx, CGRect(x: 8, y: 16, width: 84, height: 44), 5, leather, [(16, 10, silver), (55, 5, silver)])
            window(&ctx, CGRect(x: 60, y: 19.5, width: 24, height: 3.5))
            lens(&ctx, 31, 41, 15)
        case .instant:
            let ivory: Finish = [rgb(0.96, 0.94, 0.89), rgb(0.86, 0.83, 0.77), rgb(0.76, 0.73, 0.67)]
            shell(&ctx, CGRect(x: 18, y: 8, width: 64, height: 56), 7, [gray(0.27), gray(0.16), gray(0.12)], [(8, 22, ivory)])
            for (i, c) in [rgb(0.86, 0.3, 0.24), rgb(0.95, 0.68, 0.24), rgb(0.24, 0.52, 0.76)].enumerated() {
                ctx.fill(Path(CGRect(x: 47.8 + Double(i) * 1.5, y: 8.7, width: 1.2, height: 21.3)), with: .color(c.opacity(0.85)))
            }
            flash(&ctx, CGRect(x: 24, y: 13, width: 18, height: 9))
            window(&ctx, CGRect(x: 59, y: 14, width: 14, height: 7))
            ctx.fill(Path(roundedRect: CGRect(x: 28, y: 58, width: 44, height: 2), cornerRadius: 1), with: .color(.black))
            recess(&ctx, CGRect(x: 28, y: 58, width: 44, height: 2), 1)
            lens(&ctx, 50, 43, 14, bezel: graphite)
        case .rangefinder:
            plate(&ctx, CGRect(x: 12, y: 11.5, width: 10, height: 5.5), titanium, 1.5)
            plate(&ctx, CGRect(x: 72, y: 11.5, width: 12, height: 5.5), titanium, 1.5)
            knurl(&ctx, CGRect(x: 72, y: 11.5, width: 12, height: 5.5))
            shell(&ctx, CGRect(x: 6, y: 16, width: 88, height: 44), 10, leather, [(16, 11, titanium), (56, 4, titanium)])
            window(&ctx, CGRect(x: 15, y: 19.5, width: 10, height: 5.5))
            flash(&ctx, CGRect(x: 42, y: 19.5, width: 12, height: 5.5))
            window(&ctx, CGRect(x: 70, y: 19.5, width: 15, height: 5.5))
            lens(&ctx, 50, 42, 15, bezel: anodized, tint: smoke)
        case .toy:
            plate(&ctx, CGRect(x: 39, y: 5, width: 22, height: 10), obsidian, 3)
            window(&ctx, CGRect(x: 45, y: 7.5, width: 10, height: 4))
            shell(&ctx, CGRect(x: 15, y: 12, width: 70, height: 52), 9, obsidian)
            window(&ctx, CGRect(x: 21, y: 18, width: 9, height: 6))
            lens(&ctx, 50, 39, 19, bezel: [rgb(0.3, 0.44, 0.86), rgb(0.1, 0.18, 0.5), rgb(0.17, 0.28, 0.66), rgb(0.05, 0.1, 0.3)])
        case .expired:
            plate(&ctx, CGRect(x: 72, y: 11.5, width: 10, height: 5), brass, 1.5)
            let espresso: Finish = [rgb(0.27, 0.19, 0.14), rgb(0.17, 0.12, 0.08), rgb(0.12, 0.08, 0.06)]
            shell(&ctx, CGRect(x: 6, y: 16, width: 88, height: 44), 7, espresso, [(16, 10, brass)])
            window(&ctx, CGRect(x: 14, y: 19.5, width: 10, height: 5))
            flash(&ctx, CGRect(x: 64, y: 19.5, width: 20, height: 5), [rgb(1, 0.86, 0.58), rgb(0.82, 0.56, 0.26)])
            let cell = CGRect(x: 22, y: 24, width: 36, height: 36)
            ctx.fill(Path(ellipseIn: cell), with: shade([gray(0.16), gray(0.05)], cell))
            for k in [16.8, 14.8] {
                ctx.stroke(Path(ellipseIn: CGRect(x: 40 - k, y: 42 - k, width: k * 2, height: k * 2)), with: .color(.white.opacity(0.18)),
                           style: StrokeStyle(lineWidth: 1.4, dash: [1, 0.8]))
            }
            rim(&ctx, Path(ellipseIn: cell.insetBy(dx: 0.5, dy: 0.5)), cell, 1)
            lens(&ctx, 40, 42, 13, tint: rgb(0.42, 0.3, 0.16))
        }
    }
}

private extension Look.Kind {
    var assetKey: String {
        switch self {
        case .compact: "compact"
        case .disposable: "disposable"
        case .twinLens: "twinLens"
        case .slr: "slr"
        case .cine: "cine"
        case .digicam: "digicam"
        case .halfFrame: "halfFrame"
        case .instant: "instant"
        case .rangefinder: "rangefinder"
        case .toy: "toy"
        case .expired: "expired"
        }
    }
}
