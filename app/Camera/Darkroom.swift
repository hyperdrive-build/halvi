import CoreImage
import CoreImage.CIFilterBuiltins
import CoreGraphics
import Foundation
import Metal
import UniformTypeIdentifiers

/// One shot's chance and its settings: the seed for its grain, leak and dust, and its date; `grain`, relative grain
/// scale (1.0 matches photo and live viewfinder consistently via resolution-independent sizing).
nonisolated struct Shot: Sendable {
    var seed: UInt64
    var date: Date
    var stamp: Bool
    var preview = false
    var effects = true
    var frame = 1
    var grain = 1.0
    /// Simple everyday taste dials (Exposure EV, Warmth -1..+1, Film Character 0..1.5 scaling grain & halation)
    var exposureBias = 0.0
    var warmthShift = 0.0
    var characterScale = 1.0
}

nonisolated final class Darkroom: @unchecked Sendable {
    static let shared = Darkroom()
    nonisolated(unsafe) static var library: Data? = Bundle.main.url(forResource: "default", withExtension: "metallib").flatMap { try? Data(contentsOf: $0) }

    let context: CIContext
    /// Software CIContext safe for off-main background sampling without touching Metal GPU queues.
    let cpuContext: CIContext
    private let lock = NSLock()
    private var cubes: [String: Data] = [:]
    private let tasteKernel, rolloffKernel, grainKernel, highlightsKernel, layKernel: CIColorKernel?
    private let grainFineTile, grainCoarseTile: CIImage
    static let space = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
    static let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    static let cubeSize = 33

    init() {
        let ctx: CIContext
        if let device = MTLCreateSystemDefaultDevice() {
            ctx = CIContext(mtlDevice: device, options: [.workingFormat: CIFormat.RGBAh, .cacheIntermediates: true, .memoryTarget: 128])
        } else {
            ctx = CIContext(options: [.workingFormat: CIFormat.RGBAh, .cacheIntermediates: true])
        }
        context = ctx
        cpuContext = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])
        if let lib = Darkroom.library {
            tasteKernel = try? CIColorKernel(functionName: "taste", fromMetalLibraryData: lib)
            rolloffKernel = try? CIColorKernel(functionName: "rolloff", fromMetalLibraryData: lib)
            grainKernel = try? CIColorKernel(functionName: "grain", fromMetalLibraryData: lib)
            highlightsKernel = try? CIColorKernel(functionName: "highlights", fromMetalLibraryData: lib)
            layKernel = try? CIColorKernel(functionName: "lay", fromMetalLibraryData: lib)
        } else {
            tasteKernel = nil; rolloffKernel = nil; grainKernel = nil; highlightsKernel = nil; layKernel = nil
        }

        // Pre-bake two seamless 512x512 Gaussian-filtered organic dye-cloud grain tiles once at init
        // (periodic wrap-around blur avoids tile seams and cuts per-frame grain cost from ~45ms to <0.5ms).
        var px = [Float](repeating: 0.5, count: 4)
        let patch = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        if let noise = CIFilter.randomGenerator().outputImage {
            let avg = CIFilter.areaAverage()
            avg.inputImage = noise.cropped(to: patch).settingAlphaOne(in: patch); avg.extent = patch
            if let avgOut = avg.outputImage {
                ctx.render(avgOut, toBitmap: &px, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf, colorSpace: nil)
            }
        }

        func bakeTile(sigma: Double, offset: CGFloat) -> CIImage {
            let side: CGFloat = 512
            let tileRect = CGRect(x: 0, y: 0, width: side, height: side)
            guard let rand = CIFilter.randomGenerator().outputImage else {
                return CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: tileRect)
            }
            let raw = rand
                .transformed(by: CGAffineTransform(translationX: -offset, y: -offset))
                .cropped(to: tileRect)
                .settingAlphaOne(in: tileRect)
            // Tile periodically before blurring so edges wrap seamlessly with zero visible seams
            let tiled = raw.applyingFilter("CIAffineTile").cropped(to: tileRect.insetBy(dx: -16, dy: -16))
            let blurred = tiled.applyingGaussianBlur(sigma: sigma).cropped(to: tileRect)
            let gain = max(1.0, 2.0 * sigma * Double.pi.squareRoot())
            let m = CIFilter.colorMatrix(); m.inputImage = blurred
            m.rVector = CIVector(x: gain, y: 0, z: 0, w: 0)
            m.gVector = CIVector(x: 0, y: gain, z: 0, w: 0)
            m.bVector = CIVector(x: 0, y: 0, z: gain, w: 0)
            m.biasVector = CIVector(x: 0.5 - Double(px[0]) * gain, y: 0.5 - Double(px[1]) * gain, z: 0.5 - Double(px[2]) * gain, w: 0)
            let norm = (m.outputImage ?? blurred).cropped(to: tileRect)
            if let cg = ctx.createCGImage(norm, from: tileRect, format: .RGBA8, colorSpace: Darkroom.srgb) {
                return CIImage(cgImage: cg)
            }
            return norm
        }
        grainFineTile = bakeTile(sigma: 0.50, offset: 137)
        grainCoarseTile = bakeTile(sigma: 0.95, offset: 1741)
    }

    func develop(_ photo: CIImage, _ look: Look, _ shot: Shot) -> CIImage {
        guard !photo.extent.isEmpty, !photo.extent.isInfinite, photo.extent.width >= 1, photo.extent.height >= 1 else {
            return photo
        }
        var rng = Seeded(shot.seed)
        var cropped = crop(photo, look.format)
        let e = cropped.extent
        guard !e.isEmpty, !e.isInfinite, e.width >= 1, e.height >= 1 else { return photo }
        let unit = max(e.width, e.height) / 1500

        // Apply highlight- & skin-protected Exposure and Warmth taste dials in 16-bit linear light BEFORE shoulder rolloff
        // so pulling exposure down recovers highlight detail while pushing +EV / +Warmth preserves white-shirt folds & natural skin.
        if abs(shot.exposureBias) > 0.005 || abs(shot.warmthShift) > 0.005,
           let adjusted = tasteKernel?.apply(extent: e, arguments: [cropped, shot.exposureBias, shot.warmthShift]) {
            cropped = adjusted
        }

        var img = rolloffKernel?.apply(extent: e, arguments: [cropped]) ?? cropped

        // Keep native optical crispness; only subtle luminance micro-clarity for Digicam/Slide if requested
        if look.clarity > 0 {
            let f = CIFilter.sharpenLuminance(); f.inputImage = img; f.sharpness = Float(look.clarity); f.radius = Float(1.2 * unit)
            if let sharpened = f.outputImage { img = sharpened.cropped(to: e) }
        }
        // Key 3-stage optical halation & bloom off the unclipped pre-rolloff 16-bit linear `cropped` scene so
        // real specular light sources (>0.90 linear / HDR >1.0) radiate physical crimson halation around tungsten/neon.
        // For monochrome stocks, desaturate the optical source with the stock's channel weights so bloom stays strictly achromatic.
        let optical: CIImage
        if let m = look.grade.mono {
            let s = m.0 + m.1 + m.2
            let w = CIVector(x: m.0 / s, y: m.1 / s, z: m.2 / s, w: 0)
            optical = cropped.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": w, "inputGVector": w, "inputBVector": w,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            ]).cropped(to: e)
        } else {
            optical = cropped
        }
        img = colour(img, look)

        let charScale = max(0.0, min(1.5, shot.characterScale))
        // 3-stage physical film-base halation PSF (tight amber core + mid crimson scatter + soft deep-red acetate veil)
        // Computed as a single linear-light summed PSF pyramid (1/5-res 2-lobe on live viewfinder for 60fps A14/iPhone 12
        // headroom; full 3-lobe 1/4-res PSF on captured & edited photos).
        if look.halation > 0 && charScale > 0.01 {
            let h = look.halation * charScale
            let halationStages: [(radius: Double, tint: CIColor, amount: Double)] = shot.preview
                ? [
                    (radius: 5 * unit,  tint: CIColor(red: 1.00, green: 0.26, blue: 0.05), amount: h * 0.56),
                    (radius: 18 * unit, tint: CIColor(red: 0.94, green: 0.09, blue: 0.04), amount: h * 0.40)
                ]
                : [
                    (radius: 4 * unit,  tint: CIColor(red: 1.00, green: 0.30, blue: 0.06), amount: h * 0.46),
                    (radius: 13 * unit, tint: CIColor(red: 0.97, green: 0.11, blue: 0.04), amount: h * 0.34),
                    (radius: 28 * unit, tint: CIColor(red: 0.88, green: 0.05, blue: 0.03), amount: h * 0.16)
                ]
            img = multiGlow(img, from: optical, level: 0.89, stages: halationStages, add: true, scale: shot.preview ? 0.20 : 0.25)
        }
        // Subtle optical Pro-Mist bloom: silky glow over crisp underlying detail (never uniform Gaussian blur)
        if look.bloom > 0 && charScale > 0.01 {
            let b = look.bloom * charScale
            let isMono = look.grade.mono != nil
            let t1 = isMono ? CIColor(red: 1.0, green: 1.0, blue: 1.0) : CIColor(red: 1.0, green: 0.96, blue: 0.90)
            let t2 = isMono ? CIColor(red: 1.0, green: 1.0, blue: 1.0) : CIColor(red: 1.0, green: 0.97, blue: 0.93)
            let tPrev = isMono ? CIColor(red: 1.0, green: 1.0, blue: 1.0) : CIColor(red: 1.0, green: 0.96, blue: 0.91)
            let bloomStages: [(radius: Double, tint: CIColor, amount: Double)] = shot.preview
                ? [(radius: 12 * unit, tint: tPrev, amount: b * 0.62)]
                : [
                    (radius: 9 * unit,  tint: t1, amount: b * 0.44),
                    (radius: 22 * unit, tint: t2, amount: b * 0.24)
                ]
            img = multiGlow(img, from: optical, level: 0.82, stages: bloomStages, add: false, scale: shot.preview ? 0.20 : 0.25)
        }
        if !shot.preview, shot.effects, look.leaks > 0, rng.unit() < look.leaks { img = leak(img, &rng) }
        if look.vignette > 0 { img = vignette(img, look.vignette, edge: look.vignetteEdge) }
        if look.grain > 0 && charScale > 0.01 { img = grain(img, look.grain * shot.grain * charScale, size: look.grainSize, colour: look.colorGrain, tilt: look.grainTilt, &rng) }
        if !shot.preview, shot.effects, look.dust > 0 { img = dust(e.size, amount: look.dust, &rng).composited(over: img) }
        if shot.stamp, let s = look.stamp { img = stamp(on: img, s, shot.date) }
        return img
    }

    func crop(_ photo: CIImage, _ format: Look.Format) -> CIImage {
        let img = photo.transformed(by: CGAffineTransform(translationX: -photo.extent.minX, y: -photo.extent.minY))
        let w = img.extent.width, h = img.extent.height
        let ratio: Double
        switch format {
        case .ratio(let r): ratio = r
        case .square: ratio = 1
        }
        var cw = w, ch = h
        if w >= h { cw = min(w, h * ratio); ch = cw / ratio } else { ch = min(h, w * ratio); cw = ch / ratio }
        let x = ((w - cw) / 2).rounded(), y = ((h - ch) / 2).rounded()
        return img.cropped(to: CGRect(x: x, y: y, width: cw.rounded(), height: ch.rounded()))
            .transformed(by: CGAffineTransform(translationX: -x, y: -y))
    }

    func colour(_ img: CIImage, _ look: Look) -> CIImage {
        let f = CIFilter.colorCubeWithColorSpace()
        f.inputImage = img; f.cubeDimension = Float(Darkroom.cubeSize); f.cubeData = cube(look); f.colorSpace = Darkroom.space
        return (f.outputImage ?? img).cropped(to: img.extent)
    }

    func cube(_ look: Look) -> Data {
        lock.lock(); defer { lock.unlock() }
        if let c = cubes[look.id] { return c }
        let n = Darkroom.cubeSize
        var px = [Float](repeating: 1, count: n * n * n * 4)
        for b in 0..<n { for g in 0..<n { for r in 0..<n {
            let i = ((b * n + g) * n + r) * 4
            let o = look.grade.apply(Double(r) / Double(n - 1), Double(g) / Double(n - 1), Double(b) / Double(n - 1))
            px[i] = Float(o.0); px[i + 1] = Float(o.1); px[i + 2] = Float(o.2)
        } } }
        let d = px.withUnsafeBufferPointer { Data(buffer: $0) }
        cubes[look.id] = d
        return d
    }

    /// Single-pass quarter-resolution multi-stage optical PSF pyramid: extracts 16-bit linear speculars once,
    /// convolves each physical scatter lobe in linear light at 1/4 res (16x fewer pixels, identical PSF), sums
    /// the tinted lobes linearly, bilinearly upsamples once, and recombines via `layKernel`.
    func multiGlow(_ img: CIImage, from scene: CIImage, level: Double,
                   stages: [(radius: Double, tint: CIColor, amount: Double)], add: Bool, scale: Double = 0.25) -> CIImage {
        let e = img.extent
        guard e.width >= 1, e.height >= 1 else { return img }
        let smallE = CGRect(x: 0, y: 0, width: max(1, (e.width * scale).rounded()), height: max(1, (e.height * scale).rounded()))
        let sx = smallE.width / e.width, sy = smallE.height / e.height
        let down = scene.transformed(by: CGAffineTransform(scaleX: sx, y: sy)).samplingLinear().cropped(to: smallE)
        guard let hi = highlightsKernel?.apply(extent: smallE, arguments: [down, level]) else { return img }

        var acc: CIImage?
        for st in stages {
            let blurred = hi.clampedToExtent().applyingGaussianBlur(sigma: max(0.8, st.radius * scale)).cropped(to: smallE)
            let m = CIFilter.colorMatrix(); m.inputImage = blurred
            m.rVector = CIVector(x: st.tint.red * st.amount, y: 0, z: 0, w: 0)
            m.gVector = CIVector(x: 0, y: st.tint.green * st.amount, z: 0, w: 0)
            m.bVector = CIVector(x: 0, y: 0, z: st.tint.blue * st.amount, w: 0)
            guard let tinted = m.outputImage?.cropped(to: smallE) else { continue }
            if let prev = acc {
                let addF = CIFilter.additionCompositing(); addF.inputImage = tinted; addF.backgroundImage = prev
                acc = addF.outputImage?.cropped(to: smallE) ?? prev
            } else {
                acc = tinted
            }
        }
        guard let combined = acc else { return img }
        let up = combined.transformed(by: CGAffineTransform(scaleX: e.width / smallE.width, y: e.height / smallE.height)).samplingLinear().cropped(to: e)
        return layKernel?.apply(extent: e, arguments: [img, up, add ? 0 : 1]) ?? img
    }

    func leak(_ img: CIImage, _ rng: inout Seeded) -> CIImage {
        let e = img.extent
        let colours = [CIVector(x: 1, y: 0.45, z: 0.12), CIVector(x: 1, y: 0.24, z: 0.1), CIVector(x: 1, y: 0.68, z: 0.28)]
        let side = Int(rng.unit() * 4) % 4
        let along = 0.15 + rng.unit() * 0.7
        let c: CIVector
        switch side {
        case 0: c = CIVector(x: e.minX - e.width * 0.08, y: e.minY + e.height * along)
        case 1: c = CIVector(x: e.maxX + e.width * 0.08, y: e.minY + e.height * along)
        case 2: c = CIVector(x: e.minX + e.width * along, y: e.minY - e.height * 0.08)
        default: c = CIVector(x: e.minX + e.width * along, y: e.maxY + e.height * 0.08)
        }
        let r = min(e.width, e.height) * (0.22 + rng.unit() * 0.22)
        let colour = colours[Int(rng.unit() * 3) % 3]
        let amount = 0.14 + rng.unit() * 0.12
        let ramp = CIFilter.radialGradient()
        ramp.center = CGPoint(x: c.x, y: c.y); ramp.radius0 = 0; ramp.radius1 = Float(max(1, r * 1.9))
        ramp.color0 = .white; ramp.color1 = .black
        guard let rampOut = ramp.outputImage?.cropped(to: e) else { return img }
        let soft = CIFilter.gammaAdjust(); soft.inputImage = rampOut; soft.power = 2.6
        guard let softOut = soft.outputImage else { return img }
        let light = CIFilter.multiplyCompositing()
        light.inputImage = softOut
        light.backgroundImage = CIImage(color: CIColor(red: colour.x * amount, green: colour.y * amount, blue: colour.z * amount)).cropped(to: e)
        guard let lightOut = light.outputImage?.cropped(to: e) else { return img }
        let f = CIFilter.screenBlendMode(); f.inputImage = lightOut; f.backgroundImage = img
        return f.outputImage?.cropped(to: e) ?? img
    }

    func vignette(_ img: CIImage, _ amount: Double, edge: Double) -> CIImage {
        let e = img.extent, r = hypot(e.width, e.height) / 2
        guard r >= 1 else { return img }
        let g = CIFilter.radialGradient()
        g.center = CGPoint(x: e.midX, y: e.midY); g.radius0 = Float(r * 0.42); g.radius1 = Float(max(r * edge, r * 0.43))
        g.color0 = .white; g.color1 = CIColor(red: 1 - amount, green: 1 - amount, blue: 1 - amount)
        guard let gradOut = g.outputImage?.cropped(to: e) else { return img }
        let smooth = CIFilter.gammaAdjust(); smooth.inputImage = gradOut; smooth.power = 1.6
        guard let smoothOut = smooth.outputImage else { return img }
        let f = CIFilter.multiplyCompositing(); f.inputImage = smoothOut; f.backgroundImage = img
        return f.outputImage?.cropped(to: e) ?? img
    }

    func grain(_ img: CIImage, _ amount: Double, size: Double, colour: Double, tilt: Double = 0.25, _ rng: inout Seeded) -> CIImage {
        let e = img.extent
        let res = max(0.75, max(e.width, e.height) / 1800)
        func sampleTile(_ tile: CIImage, scale: Double) -> CIImage {
            let dx = (rng.unit() * 512).rounded(), dy = (rng.unit() * 512).rounded()
            let t = CGAffineTransform(scaleX: scale, y: scale).translatedBy(x: dx, y: dy)
            return tile.applyingFilter("CIAffineTile", parameters: [kCIInputTransformKey: t]).cropped(to: e)
        }
        let fine = sampleTile(grainFineTile, scale: 0.90 * res)
        let coarse = sampleTile(grainCoarseTile, scale: max(0.75, size * 0.62) * res)
        return grainKernel?.apply(extent: e, arguments: [img, fine, coarse, amount, colour, tilt]) ?? img
    }

    func dust(_ size: CGSize, amount: Double, _ rng: inout Seeded) -> CIImage {
        guard size.width >= 1, size.height >= 1 else { return CIImage.empty() }
        // Cap dust canvas at <= 1600px on longest side to prevent 12MB+ CGContext allocations & Jetsam on 3-4 GB iPhones.
        let longest = max(size.width, size.height)
        let down = min(1.0, 1600.0 / longest)
        let w = max(1, Int((size.width * down).rounded()))
        let h = max(1, Int((size.height * down).rounded()))
        let s = max(1, max(Double(w), Double(h)) / 2400)
        guard let cg = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                 bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return CIImage.empty()
        }
        for _ in 0..<Int(amount * 20) {
            let r = (0.45 + rng.unit() * rng.unit() * 1.4) * s
            cg.setFillColor(gray: 0.2 + rng.unit() * 0.35, alpha: 1)
            cg.fillEllipse(in: CGRect(x: rng.unit() * Double(w), y: rng.unit() * Double(h), width: r * (0.7 + rng.unit() * 0.6), height: r))
        }
        guard let maskImg = cg.makeImage() else { return CIImage.empty() }
        let m = CIFilter.colorMatrix()
        m.inputImage = CIImage(cgImage: maskImg, options: [.colorSpace: NSNull()]).applyingGaussianBlur(sigma: 0.45 * s)
        m.rVector = CIVector(x: 0, y: 0, z: 0, w: 0); m.gVector = CIVector(x: 0, y: 0, z: 0, w: 0); m.bVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        m.aVector = CIVector(x: 1, y: 0, z: 0, w: 0); m.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        guard let alphaOut = m.outputImage else { return CIImage.empty() }
        let white = CIFilter.colorMatrix(); white.inputImage = alphaOut
        white.rVector = CIVector(x: 0, y: 0, z: 0, w: 1); white.gVector = CIVector(x: 0, y: 0, z: 0, w: 1); white.bVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        guard let whiteOut = white.outputImage else { return CIImage.empty() }
        let scaled = down < 0.999
            ? whiteOut.transformed(by: CGAffineTransform(scaleX: size.width / Double(w), y: size.height / Double(h)))
            : whiteOut
        return scaled.cropped(to: CGRect(origin: .zero, size: size))
    }

    func stamp(on img: CIImage, _ style: Look.Stamp, _ date: Date) -> CIImage {
        let e = img.extent
        let (text, colour) = Darkroom.stampText(style, date)
        let height = max(e.width, e.height) * (style == .film ? 0.019 : 0.017)
        let digits = Segments.image(text, height: height, colour: colour, outlineAlpha: style == .film ? 0.58 : 0.78)
        guard !digits.extent.isEmpty else { return img }
        let inset = min(e.width, e.height)
        let placed = digits.transformed(by: CGAffineTransform(translationX: e.maxX - digits.extent.width - inset * 0.11, y: e.minY + inset * 0.085))
        var out = placed.composited(over: img)
        if style == .film {
            // Subtle warm quartz-LED phosphor bloom (low opacity so dark edge-contrast outline stays crisp on white fabrics)
            let glow = CIFilter.colorMatrix(); glow.inputImage = placed.applyingGaussianBlur(sigma: height * 0.14)
            glow.aVector = CIVector(x: 0, y: 0, z: 0, w: 0.24)
            if let haze = glow.outputImage?.cropped(to: e) {
                let f = CIFilter.screenBlendMode(); f.inputImage = haze; f.backgroundImage = out
                if let blended = f.outputImage { out = blended }
            }
        }
        return out.cropped(to: e)
    }

    static func stampText(_ style: Look.Stamp, _ date: Date) -> (String, CGColor) {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        switch style {
        case .film:
            return (String(format: "’%02d %2d %2d", (c.year ?? 0) % 100, c.month ?? 0, c.day ?? 0), CGColor(srgbRed: 1.0, green: 0.36, blue: 0.06, alpha: 0.96))
        case .digital:
            return (String(format: "%04d/%02d/%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0), CGColor(srgbRed: 1.0, green: 0.48, blue: 0.02, alpha: 1.0))
        }
    }

    func cgImage(_ img: CIImage) -> CGImage? { context.createCGImage(img, from: img.extent, format: .RGBA8, colorSpace: Darkroom.space) }

    func jpeg(_ cg: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.93] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    func heif(_ img: CIImage) -> Data? {
        context.heifRepresentation(of: img, format: .RGBA8, colorSpace: Darkroom.space,
                                   options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.92])
    }

    func heif(_ cg: CGImage, keeping original: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(original as CFData, nil) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.heic.identifier as CFString, 2, nil) else { return nil }
        var meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] ?? [:]
        var tiff = meta[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        tiff[kCGImagePropertyTIFFSoftware as String] = Darkroom.keeps
        tiff[kCGImagePropertyTIFFOrientation as String] = 1
        meta[kCGImagePropertyTIFFDictionary as String] = tiff
        var exif = meta[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        exif[kCGImagePropertyExifPixelXDimension as String] = cg.width
        exif[kCGImagePropertyExifPixelYDimension as String] = cg.height
        meta[kCGImagePropertyExifDictionary as String] = exif
        meta[kCGImagePropertyPixelWidth as String] = cg.width
        meta[kCGImagePropertyPixelHeight as String] = cg.height
        meta[kCGImagePropertyOrientation as String] = 1
        meta[kCGImageDestinationLossyCompressionQuality as String] = 0.92
        CGImageDestinationAddImage(dest, cg, meta as CFDictionary)
        CGImageDestinationAddImageFromSource(dest, src, 0, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    static let keeps = "com.dark.camera; the photo before its film look is image 2"

    static func original(in data: Data) -> Data? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(src) > 1,
              let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
              (meta[kCGImagePropertyTIFFDictionary as String] as? [String: Any])?[kCGImagePropertyTIFFSoftware as String] as? String == keeps
        else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.heic.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImageFromSource(dest, src, 1, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}

nonisolated struct Seeded {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}
