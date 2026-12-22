import CoreImage
import ImageIO
import Observation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

nonisolated struct Print: Identifiable, Hashable {
    let file: URL
    let look: Look
    let at: Date
    var favourite = false
    var id: URL { file }
}

@Observable final class Studio {
    let capture = Capture()
    var look: Look { didSet { if look != oldValue { UserDefaults.standard.set(look.id, forKey: "camera") } } }
    var stamp: Bool { didSet { UserDefaults.standard.set(stamp, forKey: "stamp") } }
    var stampToday: Bool { didSet { UserDefaults.standard.set(stampToday, forKey: "stampToday") } }
    var effects: Bool { didSet { UserDefaults.standard.set(effects, forKey: "effects") } }
    var favouriteLooks: Set<String> { didSet { UserDefaults.standard.set(Array(favouriteLooks).sorted(), forKey: "favouriteLooks") } }
    var flash = false
    var access: Capture.Access = .unknown
    var prints: [Print]
    var saved = 0
    var developing = 0
    var importing = 0
    var shutter = 0
    var photosDenied = false
    private var promptedPhotosDenied = false
    var failure: String?
    var lenses: [Double] = [1]
    var most = 1.0
    var focal: Double
    var card = 2.0 / 3
    var timer = 0
    var bias = 0.0 { didSet { capture.expose(bias) } }
    var kelvin: Double? { didSet { capture.balance(kelvin) } }

    init() {
        let d = UserDefaults.standard
        look = Look.named(d.string(forKey: "camera") ?? Look.shelf[0].id)
        stamp = d.object(forKey: "stamp") as? Bool ?? true
        stampToday = d.bool(forKey: "stampToday")
        effects = d.object(forKey: "effects") as? Bool ?? true
        favouriteLooks = Set(d.stringArray(forKey: "favouriteLooks") ?? [])
        focal = d.object(forKey: "focal") as? Double ?? 24
        if d.bool(forKey: "emptyAlbum") { try? FileManager.default.removeItem(at: Studio.album) }
        prints = Studio.kept()
    }

    func toggleFavouriteLook(_ id: String) {
        if favouriteLooks.contains(id) { favouriteLooks.remove(id) } else { favouriteLooks.insert(id) }
    }

    nonisolated static let album = URL.documentsDirectory.appending(path: "album", directoryHint: .isDirectory)

    static func kept() -> [Print] {
        let files = (try? FileManager.default.contentsOfDirectory(at: album, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return files.compactMap { url -> Print? in
            guard (url.pathExtension == "heic" || url.pathExtension == "jpg"),
                  let look = Look.shelf.first(where: { url.lastPathComponent.hasPrefix($0.name + " ") }) else { return nil }
            return Print(file: url, look: look, at: (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast,
                         favourite: getxattr(url.path, heart, nil, 0, 0, 0) >= 0)
        }
        .sorted { $0.at > $1.at }
    }

    nonisolated static func keep(_ data: Data?, _ look: Look, ext: String = "heic") -> URL? {
        guard let data else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let stem = "\(look.name) \(f.string(from: Date()))"
        try? FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
        for n in 1...50 {
            let url = album.appending(path: n == 1 ? "\(stem).\(ext)" : "\(stem) \(n).\(ext)")
            if (try? data.write(to: url, options: .withoutOverwriting)) != nil { return url }
        }
        return nil
    }

    nonisolated private static let heart = "com.dark.camera.favourite"

    func favour(_ file: URL, _ on: Bool) {
        let done = on ? setxattr(file.path, Studio.heart, [UInt8(1)], 1, 0, 0) : removexattr(file.path, Studio.heart, 0)
        guard done == 0 || !on, let i = prints.firstIndex(where: { $0.file == file }) else { return }
        prints[i].favourite = on
    }

    func delete(_ files: Set<URL>) {
        for f in files { try? FileManager.default.removeItem(at: f) }
        prints.removeAll { files.contains($0.file) }
    }

    func next(_ step: Int) {
        guard let i = Look.shelf.firstIndex(of: look) else { return }
        look = Look.shelf[min(max(i + step, 0), Look.shelf.count - 1)]
    }

    func start() async {
        access = await capture.start()
        lenses = capture.lenses
        most = capture.most
        focus(focal)
    }

    func flip() async {
        await capture.flip()
        lenses = capture.lenses
        most = capture.most
        focus(focal)
    }

    var widest: Double { 24 * (lenses.first ?? 1) }
    var longest: Double { 24 * most }

    func focus(_ f: Double, persist: Bool = true) {
        let next = min(max(f, widest), longest)
        if next != focal {
            focal = next
            aim()
            if persist { persistFocal() }
        } else {
            aim()
        }
    }

    func persistFocal() {
        UserDefaults.standard.set(focal, forKey: "focal")
    }

    var lens: Double { lenses.last { 24 * $0 <= focal + 0.01 } ?? lenses.first ?? 1 }
    var crop: Double { Capture.simulated ? min(1, 24 * lens / focal) : 1.0 }
    var share: (short: Double, long: Double) { Framing.share(look.format, crop: crop, card: card) }

    var presets: [Double] {
        let own = lenses.map { 24 * $0 }
        guard let minOwn = own.min() else { return [24] }
        return (own + [35.0, 50].filter { f in f > minOwn && f < longest && !own.contains { abs($0 - f) < 6 } }).sorted()
    }

    private func aim() {
        // Drive smooth native hardware ISP optical/continuous zoom directly instead of discrete lens snapping + software crop
        capture.zoom(Capture.simulated ? lens : (focal / 24.0), ramp: false)
    }

    func stop() {
        capture.stop()
    }

    var source: @Sendable () -> CIImage? {
        let c = capture
        return { c.frame }
    }

    func shoot() {
        let look = look
        let shot = Shot(seed: UInt64.random(in: 0...UInt64.max), date: Date(), stamp: stamp && look.stamp != nil, effects: effects)
        shutter += 1
        Timing.note("shoot \(look.id), access \(access)")
        guard access == .allowed else { return }
        let pressed = Date()
        let shouldFrameCut = Capture.simulated && crop < 0.999
        let share = share
        Task {
            do {
                let captured = try await capture.shoot(flash: flash)
                let whole = captured.originalData
                guard let full = captured.linearImage ?? CIImage(data: whole, options: [.applyOrientationProperty: true]) else {
                    HalviTelemetry.store.recordError(
                        feature: "capture",
                        domain: "Halvi.Capture",
                        code: "image_decode_failed",
                        sample: "CIImage nil for \(whole.count)B \(look.id)"
                    )
                    failure = "The camera didn't take the photo. Try again."
                    return
                }
                let uprightFull = full.transformed(by: CGAffineTransform(translationX: -full.extent.minX, y: -full.extent.minY))
                // Never shrink-crop full-resolution hardware captures by UI bezel aspect ratio: native ISP zoom
                // already framed the shot, and Darkroom.develop() cleanly applies `look.format` at full 9-12 MP.
                let raw = shouldFrameCut ? Framing.cut(uprightFull, share) : uprightFull
                let cut = shouldFrameCut && (share.short < 0.999 || share.long < 0.999)
                Timing.note(String(format: "capture %@ %.2f s, %d KB (%@), full %.0fx%.0f, flash %@, %@, %.0f mm",
                                   look.id, Date().timeIntervalSince(pressed), whole.count / 1024,
                                   captured.isLinearRaw ? "16b-ProRAW" : "P3-HEVC",
                                   raw.extent.width, raw.extent.height, flash ? "on" : "off", capture.front ? "front" : "back", focal))
                develop(look, shot) { dr in dr.develop(raw, look, shot) } original: { _ in cut ? Studio.encode(raw, like: whole) : whole }
            } catch is CancellationError {
                Timing.note("capture cancelled during session transition")
            } catch {
                Timing.note("capture failed: \(error)")
                HalviTelemetry.store.recordError(feature: "capture", error: error)
                failure = "The camera didn't take the photo. Try again."
            }
        }
    }

    private func develop(_ look: Look, _ shot: Shot, _ film: @escaping @Sendable (Darkroom) -> CIImage,
                         original: @escaping @Sendable (Darkroom) -> Data?) {
        Task { await developed(look, shot, film, original: original) }
    }

    private enum DevelopFailure: Error {
        case stage(String, Error, kept: Bool = false)
    }

    private func developed(_ look: Look, _ shot: Shot, _ film: @escaping @Sendable (Darkroom) -> CIImage,
                           original: @escaping @Sendable (Darkroom) -> Data?) async {
        developing += 1
        let began = Date()
        defer { developing -= 1 }
        let saveToLibrary: Bool
        if Library.on {
            let allowed = await Library.allowed()
            saveToLibrary = allowed
        } else {
            saveToLibrary = false
        }
        let result = await Task.detached { () -> Result<URL?, DevelopFailure> in
            let dr = Darkroom.shared
            let img = film(dr)
            Timing.note("develop \(look.id): film built")
            guard let data = original(dr) else { return .failure(.stage("develop", CocoaError(.fileWriteUnknown))) }
            Timing.note("develop \(look.id): original encoded, \(data.count / 1024) KB")
            guard let cg = dr.cgImage(img) else { return .failure(.stage("develop", CocoaError(.fileWriteUnknown))) }
            Timing.note("develop \(look.id): film rendered \(cg.width)x\(cg.height)")
            let heif = dr.heif(cg, keeping: data)
            let kept = heif.flatMap { Studio.keep($0, look, ext: "heic") } ?? Studio.keep(dr.jpeg(cg), look, ext: "jpg")
            guard kept != nil || saveToLibrary else {
                return .failure(.stage("save", CocoaError(.fileWriteUnknown)))
            }
            do {
                if saveToLibrary { try await Library.save(original: data, developed: cg, heif: heif, look: look, shot: shot) }
            } catch {
                // Keep the print in Halvi's album so work is never lost even if Photos fails
                return .failure(.stage("save", error, kept: kept != nil))
            }
            return .success(kept)
        }.value
        switch result {
        case .success(let file):
            if let file { prints.insert(Print(file: file, look: look, at: Date()), at: 0) }
            if Library.on && !saveToLibrary && !promptedPhotosDenied {
                promptedPhotosDenied = true
                photosDenied = true
            }
            saved += 1
            HalviTelemetry.store.recordCoreJobCompleted()
            Timing.note(String(format: "developed %@ %.2f s, %@, %@", look.id, Date().timeIntervalSince(began), saveToLibrary ? "saved" : "not saved",
                               file == nil ? "not kept in the album" : "kept in the album"))
        case .failure(.stage(let stage, let error, let kept)):
            // Refresh album so any print already kept locally before a Photos save error stays accessible via ShareLink
            prints = Studio.kept()
            Timing.note("\(stage) failed: \(error)")
            HalviTelemetry.store.recordError(feature: stage, error: error)
            if kept {
                saved += 1
                HalviTelemetry.store.recordCoreJobCompleted()
                failure = "Photos couldn’t save this shot. Open it in Halvi’s album and tap Share to save a copy."
            } else if stage == "save" {
                failure = "Couldn’t save the photo. Check available storage and try again."
            } else {
                failure = "Couldn’t apply the film look. Try again."
            }
        }
    }


    func prepare(items: [PhotosPickerItem]) async -> [Data] {
        var loaded: [Data] = []
        importing += items.count
        for item in items {
            defer { importing -= 1 }
            Timing.note("picker offers \(item.supportedContentTypes.map(\.identifier))")
            var file: Data?
            var loadError: Error?
            do {
                file = try await item.loadTransferable(type: HEIC.self)?.data
            } catch {
                loadError = error
            }
            if file == nil {
                do {
                    file = try await item.loadTransferable(type: ImportedImageFile.self)?.data
                } catch {
                    loadError = error
                }
            }
            guard let file else {
                if let loadError {
                    HalviTelemetry.store.recordError(feature: "import", error: loadError)
                } else {
                    HalviTelemetry.store.recordError(feature: "import", domain: "Halvi.Import", code: "picker_nil", sample: "PhotosPickerItem returned nil data")
                }
                failure = "That photo can't be opened."
                continue
            }
            let data = Darkroom.original(in: file) ?? file
            if Timing.on, let src = CGImageSourceCreateWithData(file as CFData, nil) {
                let m = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any]
                let tiff = m?[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
                Timing.note("picked \(file.count / 1024) KB, \(CGImageSourceGetCount(src)) images, \(m?[kCGImagePropertyPixelWidth as String] ?? 0)x\(m?[kCGImagePropertyPixelHeight as String] ?? 0), \(CGImageSourceGetType(src) ?? "" as CFString), software \(tiff?[kCGImagePropertyTIFFSoftware as String] ?? "-"), original \(data != file)")
            }
            loaded.append(data)
        }
        return loaded
    }

    func develop(sources: [Data], as chosen: Look, stamp useStamp: Bool, effects useEffects: Bool,
                 exposureBias: Double, warmthShift: Double, characterScale: Double) async {
        importing += sources.count
        for data in sources {
            defer { importing -= 1 }
            guard let img = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
                HalviTelemetry.store.recordError(feature: "import", domain: "Halvi.Import", code: "image_decode_failed", sample: "CIImage nil for \(data.count)B")
                failure = "That photo can't be opened."
                continue
            }
            let photo = SendableImage(image: img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY)))
            let shot = Shot(seed: UInt64.random(in: 0...UInt64.max), date: stampToday ? Date() : Studio.taken(img) ?? Date(),
                            stamp: useStamp && chosen.stamp != nil, effects: useEffects,
                            exposureBias: exposureBias, warmthShift: warmthShift, characterScale: characterScale)
            await developed(chosen, shot) { dr in
                dr.develop(photo.image, chosen, shot)
            } original: { _ in data }
        }
    }

    nonisolated static func originalData(at file: URL) -> Data? {
        guard let raw = try? Data(contentsOf: file) else { return nil }
        return Darkroom.original(in: raw) ?? raw
    }

    nonisolated static func taken(_ img: CIImage) -> Date? {
        let exif = img.properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        guard let s = exif?[kCGImagePropertyExifDateTimeOriginal as String] as? String else { return nil }
        let f = DateFormatter()
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.date(from: s)
    }

    nonisolated static func encode(_ img: CIImage, like original: Data) -> Data? {
        let space = Darkroom.space
        guard let src = CGImageSourceCreateWithData(original as CFData, nil),
              let cg = Darkroom.shared.context.createCGImage(img, from: img.extent, format: .RGBA8, colorSpace: space) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.heic.identifier as CFString, 1, nil) else { return nil }
        let srcMeta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any] ?? [:]
        var meta: [String: Any] = [:]
        // Preserve photographic EXIF/TIFF/GPS/IPTC tags while stripping raw DNG/MakerApple/color-profile tags
        // that belong only to the un-decoded 16-bit DNG container.
        if let gps = srcMeta[kCGImagePropertyGPSDictionary as String] { meta[kCGImagePropertyGPSDictionary as String] = gps }
        if let iptc = srcMeta[kCGImagePropertyIPTCDictionary as String] { meta[kCGImagePropertyIPTCDictionary as String] = iptc }
        var tiff = srcMeta[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        tiff[kCGImagePropertyTIFFOrientation as String] = 1
        meta[kCGImagePropertyTIFFDictionary as String] = tiff
        var exif = srcMeta[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        exif[kCGImagePropertyExifPixelXDimension as String] = cg.width
        exif[kCGImagePropertyExifPixelYDimension as String] = cg.height
        meta[kCGImagePropertyExifDictionary as String] = exif
        meta[kCGImagePropertyOrientation as String] = 1
        meta[kCGImageDestinationLossyCompressionQuality as String] = 0.92
        CGImageDestinationAddImage(dest, cg, meta as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    @MainActor
    static var hardwareSafeArea: UIEdgeInsets {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .safeAreaInsets ?? .zero
    }

    nonisolated static func thumbnail(_ img: CIImage) -> UIImage? {
        let k = min(1, 1400 / max(img.extent.width, img.extent.height))
        guard let cg = Darkroom.shared.cgImage(img.transformed(by: CGAffineTransform(scaleX: k, y: k))) else { return nil }
        return UIImage(cgImage: cg)
    }

    #if DEBUG
    func runHardwareOrientationAudit() async {
        let outDir = URL.documentsDirectory.appending(path: "verify-hw", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: outDir)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        func waitForFrame(timeoutSeconds: Double = 6.0) async -> CIImage? {
            let deadline = Date().addingTimeInterval(timeoutSeconds)
            while Date() < deadline {
                if let f = capture.frame { return f }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return nil
        }

        func savePreview(_ img: CIImage, name: String) {
            let dr = Darkroom.shared
            let k = min(1.0, 900.0 / max(img.extent.width, img.extent.height, 1))
            let scaled = img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
                .transformed(by: CGAffineTransform(scaleX: k, y: k))
            if let cg = dr.cgImage(scaled), let jpg = dr.jpeg(cg) {
                try? jpg.write(to: outDir.appending(path: name))
            }
        }

        func auditShot(label: String, overrideAngle: CGFloat?, saveName: String?) async -> [String: Any] {
            do {
                let captured = try await capture.shoot(flash: false, overrideAngle: overrideAngle)
                let orig = captured.originalData
                let src = CGImageSourceCreateWithData(orig as CFData, nil)
                let origProps = src.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [String: Any] } ?? [:]
                let origOri = (origProps[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? 1
                let origPxW = (origProps[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
                let origPxH = (origProps[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0
                let full = (captured.linearImage ?? CIImage(data: orig, options: [.applyOrientationProperty: true]))!
                let upright = full.transformed(by: CGAffineTransform(translationX: -full.extent.minX, y: -full.extent.minY))
                let dr = Darkroom.shared
                let developed = dr.develop(upright, look, Shot(seed: 42, date: Date(), stamp: false, effects: false))
                let cg = dr.cgImage(developed)!
                let heif = dr.heif(cg, keeping: orig)!
                let heifSrc = CGImageSourceCreateWithData(heif as CFData, nil)
                let heifProps0 = heifSrc.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [String: Any] } ?? [:]
                let heifProps1 = heifSrc.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 1, nil) as? [String: Any] } ?? [:]
                if let saveName {
                    savePreview(developed, name: saveName)
                }
                return [
                    "label": label,
                    "overrideAngle": overrideAngle.map { Double($0) } as Any,
                    "isLinearRaw": captured.isLinearRaw,
                    "origPixelW": origPxW,
                    "origPixelH": origPxH,
                    "origExifOrientation": origOri,
                    "uprightW": Int(upright.extent.width),
                    "uprightH": Int(upright.extent.height),
                    "developedW": cg.width,
                    "developedH": cg.height,
                    "heifImg0Ori": (heifProps0[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? -1,
                    "heifImg0W": (heifProps0[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? -1,
                    "heifImg0H": (heifProps0[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? -1,
                    "heifImg1Ori": (heifProps1[kCGImagePropertyOrientation as String] as? NSNumber)?.intValue ?? -1,
                ]
            } catch {
                return ["label": label, "error": String(describing: error)]
            }
        }

        // Capture actual rendered physical UIWindow screenshot (with live camera HUD & layout)
        func saveWindowShot(_ name: String) {
            guard let win = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap(\.windows)
                .first(where: \.isKeyWindow) else { return }
            let renderer = UIGraphicsImageRenderer(bounds: win.bounds)
            let ui = renderer.image { _ in win.drawHierarchy(in: win.bounds, afterScreenUpdates: true) }
            if let jpg = ui.jpegData(compressionQuality: 0.90) {
                try? jpg.write(to: outDir.appending(path: name))
            }
        }

        // Wait for live back preview
        try? await Task.sleep(for: .milliseconds(900))
        let backFrame = await waitForFrame()
        let backPreviewInfo = await capture.debugSnapshot()
        if let backFrame { savePreview(backFrame, name: "back-preview.jpg") }
        saveWindowShot("ui-back-live.jpg")

        var shots: [[String: Any]] = []
        shots.append(await auditShot(label: "back-default", overrideAngle: nil, saveName: "back-default.jpg"))
        shots.append(await auditShot(label: "back-portrait-90", overrideAngle: 90, saveName: "back-portrait-90.jpg"))
        shots.append(await auditShot(label: "back-landscape-0", overrideAngle: 0, saveName: "back-landscape-0.jpg"))
        shots.append(await auditShot(label: "back-landscape-180", overrideAngle: 180, saveName: "back-landscape-180.jpg"))

        // Flip to front camera
        await flip()
        try? await Task.sleep(for: .milliseconds(900))
        let frontFrame = await waitForFrame()
        let frontPreviewInfo = await capture.debugSnapshot()
        if let frontFrame { savePreview(frontFrame, name: "front-preview.jpg") }
        saveWindowShot("ui-front-live.jpg")
        shots.append(await auditShot(label: "front-portrait-90", overrideAngle: 90, saveName: "front-portrait-90.jpg"))
        shots.append(await auditShot(label: "front-landscape-180", overrideAngle: 180, saveName: nil))
        shots.append(await auditShot(label: "front-landscape-0", overrideAngle: 0, saveName: nil))

        // Flip back to back camera
        await flip()

        let report: [String: Any] = [
            "backPreview": backPreviewInfo,
            "frontPreview": frontPreviewInfo,
            "shots": shots,
        ]
        if let json = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
            try? json.write(to: outDir.appending(path: "report.json"))
            print("HW_ORIENTATION_REPORT:\n\(String(data: json, encoding: .utf8) ?? "")\nHW_VERIFY_DONE")
        }
    }
    #endif
}

struct SendableImage: @unchecked Sendable { let image: CIImage }
