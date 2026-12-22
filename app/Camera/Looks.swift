import Foundation

/// A camera on the shelf: its film's colour science, subtractive density, highlight rolloff, optical glow, grain and frame.
nonisolated struct Look: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let year: String
    let vibe: String
    let kind: Kind
    let format: Format
    let grade: Grade
    var grain = 0.08, grainSize = 1.1, grainTilt = 0.25
    var colorGrain = 0.10
    var halation = 0.0
    var bloom = 0.0
    var vignette = 0.12, vignetteEdge = 1.25
    var leaks = 0.0, dust = 0.0
    var clarity = 0.0
    var stamp: Stamp? = nil
    var heroSample = 2

    static func == (a: Look, b: Look) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
    var hasEffects: Bool { leaks > 0 || dust > 0 }
    /// Eight signature film & CCD cameras included free forever (beats Dazz Cam & OldRoll);
    /// the 3 specialty Cinema, Medium-Format & Toy cameras unlock with Halvi Pro.
    static let freeIDs: Set<String> = [
        "compact", "disposable", "mono", "halfframe", "instant", "digicam", "slide", "expired"
    ]
    var isFree: Bool { Self.freeIDs.contains(id) }

    enum Format: Sendable {
        case ratio(Double)
        case square
    }
    enum Stamp: Sendable { case film, digital }
    enum Kind: Sendable { case disposable, compact, halfFrame, instant, digicam, slr, rangefinder, twinLens, cine, toy, expired }
}

nonisolated struct Grade: Sendable {
    var temp = 0.0, tint = 0.0
    var exposure = 0.0
    var contrast = (1.0, 1.0, 1.0)
    var saturation = 1.0, warmSaturation = 1.0, warmLight = 0.0
    var density = 0.12
    var skinLift = 0.03
    var highlightRoll = 0.25
    var hueSaturation = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
    var hueLight = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    var hueShift = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
    var shadows = (0.0, 0.0, 0.0), highlights = (0.0, 0.0, 0.0)
    var black = (0.0, 0.0, 0.0), white = (1.0, 1.0, 1.0)
    var shoulder = 0.15
    var mono: (Double, Double, Double)? = nil
    var tone = (0.0, 0.0, 0.0)
    /// Physically-modeled 3×3 Inter-Image Effect (IIE) subtractive CMY dye-coupler crosstalk matrix (rows sum to 1.0
    /// so neutral greys remain balanced while chromatic layers cross-inhibit like real Kodak/Fuji silver-halide dyes).
    var crosstalk: ((Double, Double, Double), (Double, Double, Double), (Double, Double, Double))? = nil

    func apply(_ r0: Double, _ g0: Double, _ b0: Double) -> (Double, Double, Double) {
        var r = r0, g = g0, b = b0
        if exposure != 0 {
            let k = pow(2, exposure)
            r = Grade.expose(r, k); g = Grade.expose(g, k); b = Grade.expose(b, k)
        }
        r *= 1 + temp * 0.08; b *= 1 - temp * 0.08; g *= 1 - tint * 0.05
        if let m = mono {
            let l = (r * m.0 + g * m.1 + b * m.2) / (m.0 + m.1 + m.2)
            r = l; g = l; b = l
        } else {
            if let x = crosstalk {
                let lr = pow(Grade.clamp(r), 2.2), lg = pow(Grade.clamp(g), 2.2), lb = pow(Grade.clamp(b), 2.2)
                let cr = max(0, lr * x.0.0 + lg * x.0.1 + lb * x.0.2)
                let cg = max(0, lr * x.1.0 + lg * x.1.1 + lb * x.1.2)
                let cb = max(0, lr * x.2.0 + lg * x.2.1 + lb * x.2.2)
                r = pow(Grade.clamp(cr), 1 / 2.2)
                g = pow(Grade.clamp(cg), 1 / 2.2)
                b = pow(Grade.clamp(cb), 1 / 2.2)
            }
            let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
            // Taper warm saturation/lift on already-bright warm highlights so golden-lit skin stays textured, never clipped orange.
            let warmHeadroom = 1.0 - Grade.smooth(0.58, 0.92, max(r, g))
            let warm = Grade.clamp((r - b) * 2.4) * warmHeadroom
            let s = saturation * (1 + (warmSaturation - 1) * warm), k = 1 + warmLight * warm
            r = (l + (r - l) * s) * k; g = (l + (g - l) * s) * k; b = (l + (b - l) * s) * k
            (r, g, b) = mixAndShape(r, g, b)
        }
        r = Grade.curve(Grade.clamp(r), contrast.0)
        g = Grade.curve(Grade.clamp(g), contrast.1)
        b = Grade.curve(Grade.clamp(b), contrast.2)

        let l = Grade.clamp(0.2126 * r + 0.7152 * g + 0.0722 * b)
        // Smooth Kodak/ARRI highlight desaturation so bright skies, lamps and specular skin glow cleanly
        if mono == nil, highlightRoll > 0, l > 0.72 {
            let t = Grade.smooth(0.72, 1.0, l) * highlightRoll
            r = r + (l - r) * t; g = g + (l - g) * t; b = b + (l - b) * t
        }
        // Anchor deep black: shadow tint lives in mid-shadows and tapers cleanly to 0 at pure black
        let blackAnchor = min(1.0, l / 0.12)
        let sw = (1 - l) * (1 - l) * blackAnchor
        let hw = l * l * (1 - Grade.smooth(0.92, 1.0, l) * 0.5)
        let mw = 4 * l * (1 - l)
        r += shadows.0 * sw + highlights.0 * hw + tone.0 * mw
        g += shadows.1 * sw + highlights.1 * hw + tone.1 * mw
        b += shadows.2 * sw + highlights.2 * hw + tone.2 * mw
        if shoulder > 0 { r = Grade.roll(r, shoulder); g = Grade.roll(g, shoulder); b = Grade.roll(b, shoulder) }
        r = black.0 + Grade.clamp(r) * (white.0 - black.0)
        g = black.1 + Grade.clamp(g) * (white.1 - black.1)
        b = black.2 + Grade.clamp(b) * (white.2 - black.2)
        return (Grade.clamp(r), Grade.clamp(g), Grade.clamp(b))
    }

    static let hueCentres = [0.0, 30, 60, 120, 180, 240]

    func mixAndShape(_ r: Double, _ g: Double, _ b: Double) -> (Double, Double, Double) {
        let hi = max(r, g, b), lo = min(r, g, b), c = hi - lo
        guard c > 1e-4 else { return (r, g, b) }
        var h = hi == r ? (g - b) / c : hi == g ? 2 + (b - r) / c : 4 + (r - g) / c
        h = (h * 60).truncatingRemainder(dividingBy: 360); if h < 0 { h += 360 }

        var sat = 1.0, light = 0.0, turn = 0.0
        for (i, centre) in Grade.hueCentres.enumerated() {
            var d = abs(h - centre); d = min(d, 360 - d)
            let w = d < 45 ? 0.5 + 0.5 * cos(d / 45 * .pi) : 0
            sat += w * (hueSaturation[i] - 1); light += w * hueLight[i]; turn += w * hueShift[i]
        }

        // Skin-tone protection zone (hue ~24 deg, moderate-to-high chroma): keep faces natural, luminous, and never garish orange
        var dSkin = abs(h - 24); dSkin = min(dSkin, 360 - dSkin)
        let skinHueW = exp(-(dSkin * dSkin) / (22 * 22))
        let skinW = skinHueW * Grade.smooth(0.06, 0.22, c) * (1 - Grade.smooth(0.55, 0.85, c))
        // Protect already-saturated warm skin from double-stacked orange amplification under golden light or +Warmth tuning
        let skinOversat = skinHueW * Grade.smooth(0.24, 0.62, c)
        if sat > 1.0 { sat = 1.0 + (sat - 1.0) * (1.0 - skinHueW * 0.65) }
        sat *= 1.0 - skinOversat * 0.22

        var (r, g, b) = (r, g, b)
        if turn != 0 {
            let h2 = ((h + turn).truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
            let x = c * (1 - abs(h2.truncatingRemainder(dividingBy: 2) - 1))
            let (r1, g1, b1): (Double, Double, Double) = switch Int(h2) {
            case 0: (c, x, 0) case 1: (x, c, 0) case 2: (0, c, x) case 3: (0, x, c) case 4: (x, 0, c) default: (c, 0, x)
            }
            (r, g, b) = (r1 + lo, g1 + lo, b1 + lo)
        }
        let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
        // Subtractive CMY film density: saturated non-skin colors grow deeper and richer instead of neon
        let densFactor = 1 - density * c * (1 - skinW * 0.85)
        let skinFactor = 1 + skinLift * skinW
        let k = (1 + light * min(1, c * 4)) * densFactor * skinFactor
        return ((l + (r - l) * sat) * k, (l + (g - l) * sat) * k, (l + (b - l) * sat) * k)
    }

    static func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
    static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = clamp((x - a) / (b - a))
        return t * t * (3 - 2 * t)
    }
    static func roll(_ x: Double, _ k: Double) -> Double {
        guard x > 0.65 else { return x }
        let t = (x - 0.65) / 0.35
        let compressed = t / (1 + t * k * 0.85) * (1 + k * 0.85)
        return 0.65 + min(compressed, 1) * 0.35
    }
    static func expose(_ x: Double, _ k: Double) -> Double {
        let lin = pow(max(x, 0), 2.2) * k
        let rolled = k > 1 ? lin / (1 + max(0, lin - 0.82) * 0.65) : lin
        return pow(min(rolled, 1), 1 / 2.2)
    }
    static func curve(_ x: Double, _ c: Double) -> Double {
        x < 0.5 ? 0.5 * pow(2 * x, c) : 1 - 0.5 * pow(2 * (1 - x), c)
    }
}

nonisolated extension Look {
    static let shelf: [Look] = [
        // 1. Point & Shoot (Kodak Gold 200 / Everyday Hero): warm golden light, natural luminous skin, deep anchored shadows, tamed greens
        Look(id: "compact", name: "Point & Shoot", year: "’95", vibe: "Warm everyday", kind: .compact, format: .ratio(1.5),
             grade: Grade(temp: 0.14, tint: -0.01, exposure: 0.02, contrast: (1.13, 1.12, 1.09), saturation: 1.02, warmSaturation: 1.03, warmLight: 0.02,
                          density: 0.18, skinLift: 0.02, highlightRoll: 0.34,
                          hueSaturation: [1.06, 0.96, 1.02, 0.84, 0.88, 0.92],
                          hueLight: [0.01, 0.015, 0.01, -0.07, -0.02, -0.06],
                          hueShift: [4, 1, -4, -12, 6, 4],
                          shadows: (-0.012, 0.004, 0.014), highlights: (0.016, 0.010, -0.008),
                          black: (0.010, 0.012, 0.014), white: (1.0, 0.996, 0.986), shoulder: 0.28, tone: (0.010, 0.004, -0.004),
                          crosstalk: ((1.03, 0.01, -0.04), (-0.01, 1.02, -0.01), (-0.02, 0.02, 1.00))),
             grain: 0.095, grainSize: 1.05, grainTilt: 0.2, colorGrain: 0.10, bloom: 0.16, vignette: 0.12, leaks: 0.08, dust: 0.08, stamp: .film, heroSample: 2),

        // 2. Disposable (Fuji Superia / QuickSnap 400): punchy nostalgic 90s snapshot, clean emerald shadow hint, lively reds
        Look(id: "disposable", name: "Disposable", year: "’98", vibe: "90s snapshot", kind: .disposable, format: .ratio(1.5),
             grade: Grade(temp: 0.03, tint: -0.04, exposure: 0.04, contrast: (1.22, 1.20, 1.14), saturation: 1.09, warmSaturation: 1.08, warmLight: 0.03,
                          density: 0.20, skinLift: 0.03, highlightRoll: 0.26,
                          hueSaturation: [1.15, 1.03, 1.02, 0.96, 0.94, 0.98],
                          hueLight: [0.0, 0.02, 0.01, -0.04, -0.01, -0.05],
                          hueShift: [3, 0, -4, 5, 0, 2],
                          shadows: (-0.012, 0.012, 0.014), highlights: (0.024, 0.014, -0.018),
                          black: (0.014, 0.018, 0.018), white: (1.0, 0.996, 0.978), shoulder: 0.22, tone: (0.002, 0.006, -0.002)),
             grain: 0.18, grainSize: 1.25, grainTilt: 0.3, colorGrain: 0.14, halation: 0.18, bloom: 0.18, vignette: 0.22, leaks: 0.20, dust: 0.18, stamp: .film, heroSample: 1),

        // 3. Square 120 (Kodak Portra 400 Medium Format): natural flattering skin, pastel skies, creamy highlights, open rich shadows
        Look(id: "square", name: "Square 120", year: "’79", vibe: "Soft portrait", kind: .twinLens, format: .square,
             grade: Grade(temp: 0.07, tint: 0.03, exposure: 0.02, contrast: (1.06, 1.06, 1.04), saturation: 0.93, warmSaturation: 1.00, warmLight: 0.015,
                          density: 0.14, skinLift: 0.02, highlightRoll: 0.40,
                          hueSaturation: [0.95, 0.92, 0.92, 0.78, 0.86, 0.90],
                          hueLight: [0.015, 0.02, 0.015, -0.04, 0.02, -0.01],
                          hueShift: [4, 1, -4, -12, 6, 4],
                          shadows: (0.010, 0.004, -0.004), highlights: (0.014, 0.009, -0.004),
                          black: (0.015, 0.014, 0.014), white: (1.0, 0.997, 0.990), shoulder: 0.36, tone: (0.008, 0.004, -0.002),
                          crosstalk: ((1.02, 0.01, -0.03), (-0.01, 1.01, 0.00), (0.00, 0.02, 0.98))),
             grain: 0.065, grainSize: 0.85, grainTilt: 0.15, colorGrain: 0.08, bloom: 0.18, vignette: 0.08, heroSample: 2),

        // 4. Slide (Fujichrome Velvia / Kodachrome 64): velvety deep subtractive colours, crisp blacks, luminous skies
        Look(id: "slide", name: "Slide", year: "’90", vibe: "Vivid color", kind: .slr, format: .ratio(1.5),
             grade: Grade(temp: 0.03, tint: 0.05, exposure: 0.01, contrast: (1.17, 1.16, 1.14), saturation: 1.12, warmSaturation: 1.03, warmLight: 0.01,
                          density: 0.25, skinLift: 0.025, highlightRoll: 0.24,
                          hueSaturation: [1.08, 0.98, 1.08, 1.08, 1.10, 1.16],
                          hueLight: [-0.01, 0.02, 0.0, -0.06, -0.05, -0.10],
                          hueShift: [2, 1, -2, 5, -3, -2],
                          shadows: (0.004, -0.006, 0.014), highlights: (0.010, 0.006, 0.0),
                          black: (0.004, 0.004, 0.006), white: (1.0, 1.0, 1.0), shoulder: 0.20,
                          crosstalk: ((1.08, -0.04, -0.04), (-0.03, 1.06, -0.03), (-0.03, -0.03, 1.06))),
             grain: 0.055, grainSize: 0.85, grainTilt: 0.1, colorGrain: 0.08, vignette: 0.14, clarity: 0.10, heroSample: 1),

        // 5. Cine (CineStill 800T / Vision3 500T): cool teal-slate shadows, warm amber lights, vivid physical crimson halation
        Look(id: "cine", name: "Cine", year: "’85", vibe: "Night glow", kind: .cine, format: .ratio(1.85),
             grade: Grade(temp: -0.20, tint: -0.06, exposure: 0.03, contrast: (1.16, 1.15, 1.11), saturation: 0.96, warmSaturation: 1.16, warmLight: 0.05,
                          density: 0.22, skinLift: 0.035, highlightRoll: 0.30,
                          hueSaturation: [1.14, 1.06, 1.04, 0.84, 1.08, 0.98],
                          hueLight: [0.02, 0.03, 0.02, -0.06, -0.01, -0.06],
                          hueShift: [4, -2, -5, 14, -8, -4],
                          shadows: (-0.032, 0.008, 0.036), highlights: (0.028, 0.012, -0.016),
                          black: (0.008, 0.013, 0.020), white: (1.0, 0.994, 0.985), shoulder: 0.28, tone: (-0.010, 0.004, 0.010),
                          crosstalk: ((1.06, -0.02, -0.04), (-0.02, 1.03, -0.01), (-0.03, 0.04, 0.99))),
             grain: 0.14, grainSize: 1.15, grainTilt: 0.25, colorGrain: 0.12, halation: 1.85, bloom: 0.18, vignette: 0.18, heroSample: 3),

        // 6. Digicam (Canon IXUS / Ricoh CCD 2004): crisp vibrant 2000s flash-ready digital, cool clean whites, lively cyan-blues
        Look(id: "digicam", name: "Digicam", year: "’04", vibe: "2000s crisp", kind: .digicam, format: .ratio(4.0 / 3),
             grade: Grade(temp: -0.14, tint: -0.03, exposure: 0.06, contrast: (1.19, 1.18, 1.16), saturation: 1.09, warmSaturation: 1.03, warmLight: 0.03,
                          density: 0.14, skinLift: 0.035, highlightRoll: 0.18,
                          hueSaturation: [1.08, 1.01, 1.04, 0.98, 1.14, 1.12],
                          hueLight: [0.01, 0.02, 0.02, -0.02, 0.03, -0.04],
                          hueShift: [-2, 0, 2, 4, -5, -4],
                          shadows: (-0.010, 0.004, 0.020), highlights: (-0.006, 0.004, 0.014),
                          black: (0.006, 0.008, 0.012), white: (1.0, 1.0, 1.0), shoulder: 0.16),
             grain: 0.06, grainSize: 0.95, grainTilt: 0.15, colorGrain: 0.22, bloom: 0.24, vignette: 0.06, clarity: 0.32, stamp: .digital, heroSample: 3),

        // 7. Half Frame (Fujifilm Classic Chrome): editorial magazine look — muted sophisticated primaries, deep rich shadows, warm honey highlights
        Look(id: "halfframe", name: "Half Frame", year: "’66", vibe: "Editorial film", kind: .halfFrame, format: .ratio(4.0 / 3),
             grade: Grade(temp: 0.10, tint: 0.0, exposure: 0.03, contrast: (1.21, 1.20, 1.16), saturation: 0.78, warmSaturation: 1.10, warmLight: 0.03,
                          density: 0.28, skinLift: 0.035, highlightRoll: 0.34,
                          hueSaturation: [0.88, 0.94, 0.84, 0.66, 0.78, 0.74],
                          hueLight: [-0.03, 0.02, 0.0, -0.09, -0.05, -0.09],
                          hueShift: [6, 2, -6, -12, -8, 8],
                          shadows: (-0.012, -0.002, 0.014), highlights: (0.030, 0.018, -0.016),
                          black: (0.008, 0.009, 0.011), white: (1.0, 0.990, 0.970), shoulder: 0.30, tone: (0.012, 0.006, -0.008)),
             grain: 0.10, grainSize: 1.05, grainTilt: 0.2, colorGrain: 0.09, halation: 0.12, bloom: 0.14, vignette: 0.18, leaks: 0.10, dust: 0.12, heroSample: 3),

        // 8. Instant (Polaroid SX-70 Dreamy): rich emerald-cool shadows, creamy pastel highlights, soft optical bloom (never washed out)
        Look(id: "instant", name: "Instant", year: "’78", vibe: "Dreamy faded", kind: .instant, format: .square,
             grade: Grade(temp: 0.12, tint: 0.03, exposure: 0.04, contrast: (1.10, 1.09, 1.04), saturation: 0.86, warmSaturation: 1.06, warmLight: 0.04,
                          density: 0.16, skinLift: 0.028, highlightRoll: 0.40,
                          hueSaturation: [0.92, 0.96, 0.90, 0.80, 0.86, 0.86],
                          hueLight: [0.02, 0.04, 0.03, -0.03, 0.02, 0.0],
                          hueShift: [5, 2, -4, 8, -4, 4],
                          shadows: (-0.008, 0.014, 0.018), highlights: (0.032, 0.018, -0.018),
                          black: (0.020, 0.022, 0.026), white: (1.0, 0.990, 0.972), shoulder: 0.38, tone: (0.014, 0.008, -0.004)),
             grain: 0.09, grainSize: 1.0, grainTilt: 0.2, colorGrain: 0.10, bloom: 0.28, vignette: 0.16, dust: 0.12, heroSample: 2),

        // 9. Mono 400 (Leica Monochrom / Kodak Tri-X 400): rich deep blacks, glowing luminous skin, dramatic skies, tactile silver grain
        Look(id: "mono", name: "Mono 400", year: "’72", vibe: "Classic B&W", kind: .rangefinder, format: .ratio(1.5),
             grade: Grade(exposure: 0.03, contrast: (1.30, 1.30, 1.30),
                          black: (0.006, 0.006, 0.006), white: (1.0, 1.0, 1.0), shoulder: 0.28,
                          mono: (0.36, 0.50, 0.14)),
             grain: 0.14, grainSize: 1.15, grainTilt: 0.25, colorGrain: 0.0, bloom: 0.10, vignette: 0.16, dust: 0.10, heroSample: 1),

        // 10. Toy (Holga / Atmospheric Moody): rich amber-cool drama, tasteful deep optical corners, artistic contrast
        Look(id: "toy", name: "Toy", year: "’82", vibe: "Moody vignette", kind: .toy, format: .square,
             grade: Grade(temp: 0.20, tint: -0.02, exposure: 0.03, contrast: (1.24, 1.22, 1.16), saturation: 1.04, warmSaturation: 1.10, warmLight: 0.03,
                          density: 0.24, skinLift: 0.035, highlightRoll: 0.28,
                          hueSaturation: [1.10, 1.04, 1.02, 0.84, 0.90, 0.92],
                          hueLight: [0.0, 0.02, 0.0, -0.08, -0.04, -0.08],
                          hueShift: [4, 2, -6, 6, -6, 2],
                          shadows: (-0.018, 0.004, 0.028), highlights: (0.032, 0.018, -0.020),
                          black: (0.006, 0.007, 0.010), white: (1.0, 0.990, 0.972), shoulder: 0.26),
             grain: 0.14, grainSize: 1.2, grainTilt: 0.25, colorGrain: 0.12, halation: 0.26, bloom: 0.22, vignette: 0.52, vignetteEdge: 1.0, leaks: 0.26, dust: 0.16, heroSample: 2),

        // 11. Expired (Fujifilm Classic Negative / Warm Vintage): unmistakable dusty sage-teal shadows + warm amber-rose print highlights
        Look(id: "expired", name: "Expired", year: "’89", vibe: "Warm vintage", kind: .expired, format: .ratio(1.5),
             grade: Grade(temp: 0.22, tint: 0.10, exposure: 0.03, contrast: (1.16, 1.17, 1.10), saturation: 0.84, warmSaturation: 1.10, warmLight: 0.04,
                          density: 0.24, skinLift: 0.035, highlightRoll: 0.34,
                          hueSaturation: [1.04, 1.02, 0.86, 0.70, 0.84, 0.78],
                          hueLight: [0.0, 0.02, 0.0, -0.08, -0.02, -0.06],
                          hueShift: [-8, 2, -12, 22, -14, 8],
                          shadows: (-0.018, 0.014, 0.018), highlights: (0.044, 0.014, -0.028),
                          black: (0.024, 0.026, 0.026), white: (1.0, 0.984, 0.958), shoulder: 0.32, tone: (0.022, 0.004, -0.012)),
             grain: 0.15, grainSize: 1.2, grainTilt: 0.25, colorGrain: 0.13, halation: 0.22, bloom: 0.22, vignette: 0.24, leaks: 0.38, dust: 0.28, stamp: .film, heroSample: 2),
    ]

    static func named(_ id: String) -> Look { shelf.first { $0.id == id } ?? shelf[0] }
}
