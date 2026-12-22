@preconcurrency import AVFoundation
import CoreImage
import ImageIO
import MoneyKit
import QuartzCore
import UIKit
import UniformTypeIdentifiers

nonisolated struct CapturedFrame: @unchecked Sendable {
    /// 16-bit floating-point linear HDR image straight from ProRAW / 12-bit Bayer RAW (nil on fallback HEIC)
    let linearImage: CIImage?
    /// Clean Display P3 original data kept for Apple Photos non-destructive Revert
    let originalData: Data
    let isLinearRaw: Bool
}

nonisolated final class Capture: NSObject, @unchecked Sendable {
    enum Access { case unknown, allowed, denied }

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "capture")
    private let videoOut = AVCaptureVideoDataOutput()
    private let photoOut = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var rotationObs: NSKeyValueObservation?
    private weak var previewLayer: CALayer?
    private var previewLayerMounted = false
    private var interfaceOrientation: UIInterfaceOrientation = .portrait
    private var loggedPreviewFrame = false
    private let lock = NSLock()
    private var latest: CIImage?
    private var waiting: [Int64: CheckedContinuation<CapturedFrame, Error>] = [:]
    private var configured = false
    private(set) var front = false
    private(set) var lenses: [Double] = [1]
    private(set) var most = 1.0
    private var scene: CIImage?
    private var sceneZoom = 1.0
    private(set) var bias = 0.0
    private(set) var kelvin: Double?

    static var simulated: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    var frame: CIImage? {
        lock.lock(); defer { lock.unlock() }
        if var scene {
            if sceneZoom > 1 {
                let e = scene.extent, w = e.width / sceneZoom, h = e.height / sceneZoom
                let r = CGRect(x: e.midX - w / 2, y: e.midY - h / 2, width: w, height: h).integral
                scene = scene.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY))
                    .transformed(by: CGAffineTransform(scaleX: e.width / r.width, y: e.height / r.height))
            }
            if bias != 0 { scene = scene.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: bias]) }
            if let kelvin {
                let damped = 5500 + (kelvin - 5500) * 0.55
                scene = scene.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: damped, y: 0), "inputTargetNeutral": CIVector(x: 5500, y: 0)])
            }
            return scene
        }
        return latest
    }

    var hasFlash: Bool { !Capture.simulated && (input?.device.hasFlash ?? false) }

    func start() async -> Access {
        if Capture.simulated {
            scene = Capture.standIn()
            lenses = [1, 2]
            most = 10
            return .allowed
        }
        let wasUndetermined = AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        if wasUndetermined {
            await MainActor.run {
                MoneyFunnel.shared.recordPermissionOutcome(
                    appID: HalviTelemetry.config.appID,
                    kind: .camera,
                    granted: granted,
                    stepID: "camera_launch"
                )
            }
        }
        guard granted else { return .denied }
        await MainActor.run { UIDevice.current.beginGeneratingDeviceOrientationNotifications() }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            queue.async {
                if !self.configured { self.configure() }
                if !self.session.isRunning { self.session.startRunning() }
                c.resume()
            }
        }
        return .allowed
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
            self.failWaiting(CancellationError())
        }
    }

    func flip() async {
        guard !Capture.simulated else { return }
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            queue.async {
                self.failWaiting(CancellationError())
                self.front.toggle()
                self.session.beginConfiguration()
                self.useCamera()
                self.session.commitConfiguration()
                c.resume()
            }
        }
    }

    private func failWaiting(_ error: Error) {
        lock.lock()
        let pending = waiting
        waiting.removeAll()
        lock.unlock()
        for (_, cont) in pending { cont.resume(throwing: error) }
    }

    func zoom(_ display: Double, ramp: Bool) {
        if Capture.simulated { lock.lock(); sceneZoom = display; lock.unlock(); return }
        queue.async { [weak self] in
            guard let self, let device = self.input?.device else { return }
            let mult = max(device.displayVideoZoomFactorMultiplier, 0.01)
            let lo = device.minAvailableVideoZoomFactor
            let hi = max(lo, device.maxAvailableVideoZoomFactor)
            let f = min(max(display / mult, lo), hi)
            guard f.isFinite, (try? device.lockForConfiguration()) != nil else { return }
            if ramp { device.ramp(toVideoZoomFactor: f, withRate: 16) } else { device.cancelVideoZoomRamp(); device.videoZoomFactor = f }
            device.unlockForConfiguration()
        }
    }

    func expose(_ ev: Double) {
        lock.lock(); bias = ev; lock.unlock()
        settle()
    }

    func balance(_ k: Double?) {
        lock.lock(); kelvin = k; lock.unlock()
        settle()
    }

    private func settle() {
        guard !Capture.simulated else { return }
        lock.lock(); let ev = bias, k = kelvin; lock.unlock()
        queue.async { [weak self] in
            guard let self, let device = self.input?.device else { return }
            guard (try? device.lockForConfiguration()) != nil else { return }
            device.setExposureTargetBias(Float(min(max(ev, Double(device.minExposureTargetBias)), Double(device.maxExposureTargetBias))))
            if let k, device.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
                var g = device.deviceWhiteBalanceGains(for: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: Float(k), tint: 0))
                let most = max(1, device.maxWhiteBalanceGain)
                g.redGain = min(max(g.redGain, 1), most); g.greenGain = min(max(g.greenGain, 1), most); g.blueGain = min(max(g.blueGain, 1), most)
                device.setWhiteBalanceModeLocked(with: g)
            } else if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            device.unlockForConfiguration()
        }
    }

    func focus(at p: CGPoint) {
        guard !Capture.simulated else { return }
        queue.async { [weak self] in
            guard let self, let device = self.input?.device else { return }
            let x = min(max(p.y, 0), 1)
            let y = min(max(self.front ? p.x : 1 - p.x, 0), 1)
            let point = CGPoint(x: x, y: y)
            guard (try? device.lockForConfiguration()) != nil else { return }
            if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = point; device.focusMode = .autoFocus }
            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = point; device.exposureMode = .autoExpose }
            device.unlockForConfiguration()
        }
    }

    private struct WeakLayerBox: @unchecked Sendable {
        weak var layer: CALayer?
    }

    @MainActor
    func attachPreviewLayer(_ layer: CALayer, interfaceOrientation orientation: UIInterfaceOrientation) {
        let mounted = layer.superlayer != nil
        let effective: UIInterfaceOrientation = orientation == .unknown ? .portrait : orientation
        let box = WeakLayerBox(layer: layer)
        queue.async { [weak self] in
            guard let self else { return }
            let resolvedLayer = box.layer
            let layerChanged = self.previewLayer !== resolvedLayer || self.previewLayerMounted != mounted
            let orientationChanged = self.interfaceOrientation != effective
            self.previewLayer = resolvedLayer
            self.previewLayerMounted = mounted
            self.interfaceOrientation = effective
            guard self.configured, let device = self.input?.device else { return }
            if layerChanged {
                self.rebuildRotationCoordinator(for: device)
            } else if orientationChanged {
                self.applyPreviewRotation()
            }
        }
    }

    nonisolated static func interfacePreviewAngle(_ orientation: UIInterfaceOrientation, front: Bool) -> CGFloat {
        switch orientation {
        case .portrait: return 90
        case .portraitUpsideDown: return 270
        case .landscapeLeft: return front ? 0 : 180
        case .landscapeRight: return front ? 180 : 0
        default: return 90
        }
    }

    nonisolated static func deviceCaptureFallbackAngle(_ deviceOrientation: UIDeviceOrientation, interfaceOrientation: UIInterfaceOrientation, front: Bool) -> CGFloat {
        switch deviceOrientation {
        case .portrait: return 90
        case .portraitUpsideDown: return 270
        case .landscapeLeft: return front ? 180 : 0
        case .landscapeRight: return front ? 0 : 180
        default: return interfacePreviewAngle(interfaceOrientation, front: front)
        }
    }

    private func resolvedPreviewAngle() -> CGFloat {
        // AVFoundation returns 0° (landscape) if no live window-backed preview layer is attached.
        // Only trust coordinator's preview angle when a mounted layer is attached AND it does not contradict Portrait UI.
        if previewLayerMounted, previewLayer != nil, let coord = rotation {
            let angle = coord.videoRotationAngleForHorizonLevelPreview
            if !(interfaceOrientation == .portrait && angle == 0) {
                return angle
            }
        }
        return Self.interfacePreviewAngle(interfaceOrientation, front: front)
    }

    private func resolvedCaptureAngle(deviceOrientation: UIDeviceOrientation) -> CGFloat {
        // When held upright or sideways, RotationCoordinator tracks physical gravity accurately.
        // When lying flat (.faceUp/.faceDown) or before gravity settles, fall back to interface-aligned portrait.
        let flat = deviceOrientation == .faceUp || deviceOrientation == .faceDown || deviceOrientation == .unknown
        if let coord = rotation {
            let angle = coord.videoRotationAngleForHorizonLevelCapture
            if !flat || !(interfaceOrientation == .portrait && angle == 0) {
                return angle
            }
        }
        return Self.deviceCaptureFallbackAngle(deviceOrientation, interfaceOrientation: interfaceOrientation, front: front)
    }

    private func applyPreviewRotation() {
        guard let conn = videoOut.connection(with: .video) else { return }
        let angle = resolvedPreviewAngle()
        if conn.isVideoRotationAngleSupported(angle) {
            conn.videoRotationAngle = angle
        }
        if conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = front
        }
        loggedPreviewFrame = false
    }

    private func rebuildRotationCoordinator(for device: AVCaptureDevice) {
        rotationObs?.invalidate()
        rotationObs = nil
        if previewLayerMounted, let layer = previewLayer {
            rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: layer)
            rotationObs = rotation?.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, _ in
                guard let self else { return }
                self.queue.async {
                    self.applyPreviewRotation()
                }
            }
        } else {
            rotation = nil
        }
        applyPreviewRotation()
    }

    func shoot(flash: Bool) async throws -> CapturedFrame {
        try await shoot(flash: flash, overrideAngle: nil)
    }

    private enum CaptureRetrySignal: Error { case sessionWarming }

    func shoot(flash: Bool, overrideAngle: CGFloat?) async throws -> CapturedFrame {
        if Capture.simulated {
            guard let scene = frame, let data = Darkroom.shared.heif(scene) else { throw CocoaError(.fileNoSuchFile) }
            return CapturedFrame(linearImage: scene, originalData: data, isLinearRaw: false)
        }
        let deviceOrientation = await MainActor.run { UIDevice.current.orientation }
        do {
            return try await shootOnce(flash: flash, overrideAngle: overrideAngle, deviceOrientation: deviceOrientation, allowProRAW: true, safeFallback: false)
        } catch CaptureRetrySignal.sessionWarming {
            // Shutter tapped right after foregrounding or camera flip while AVCaptureSession / connection
            // is finishing startup (eliminates NSCocoaErrorDomain 256 false capture errors).
            try? await Task.sleep(for: .milliseconds(250))
            do {
                return try await shootOnce(flash: flash, overrideAngle: overrideAngle, deviceOrientation: deviceOrientation, allowProRAW: true, safeFallback: true)
            } catch CaptureRetrySignal.sessionWarming {
                throw CancellationError()
            } catch let err as NSError where err.domain == AVFoundationErrorDomain {
                Timing.note("capture retry safe-HEVC after warm AVFoundation error \(err.code): \(err.localizedDescription)")
                return try await shootOnce(flash: false, overrideAngle: overrideAngle, deviceOrientation: deviceOrientation, allowProRAW: false, safeFallback: true)
            }
        } catch let err as NSError where err.domain == AVFoundationErrorDomain {
            // AVFoundationErrorDomain -11800 (FigCapture pipeline rejection on ProRAW, flash, zoom switchover,
            // or max-dimension quality requests) — automatically retry once in safe 12MP P3-HEVC balanced mode
            // so the shutter tap still saves a clean photo instead of silently dropping the shot.
            Timing.note("capture retry safe-HEVC after AVFoundation error \(err.code): \(err.localizedDescription)")
            return try await shootOnce(flash: false, overrideAngle: overrideAngle, deviceOrientation: deviceOrientation, allowProRAW: false, safeFallback: true)
        }
    }

    private func shootOnce(
        flash: Bool,
        overrideAngle: CGFloat?,
        deviceOrientation: UIDeviceOrientation,
        allowProRAW: Bool,
        safeFallback: Bool
    ) async throws -> CapturedFrame {
        try await withCheckedThrowingContinuation { c in
            queue.async {
                if self.configured && !self.session.isRunning {
                    self.session.startRunning()
                }
                guard self.session.isRunning,
                      let conn = self.photoOut.connection(with: .video),
                      conn.isEnabled, conn.isActive else {
                    c.resume(throwing: CaptureRetrySignal.sessionWarming)
                    return
                }
                // Prefer Apple ProRAW on Pro iPhones (multi-frame fused 12-bit linear DNG with local tone map).
                // On non-Pro iPhones without ProRAW (or safe retry), use full-quality multi-frame Display P3 HEVC.
                let rawType: OSType?
                if allowProRAW,
                   !self.front,
                   self.photoOut.isAppleProRAWEnabled,
                   let pro = self.photoOut.availableRawPhotoPixelFormatTypes.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }) {
                    rawType = pro
                } else {
                    rawType = nil
                }
                let settings: AVCapturePhotoSettings
                if let rawType {
                    settings = AVCapturePhotoSettings(rawPixelFormatType: rawType)
                    settings.photoQualityPrioritization = .balanced
                } else {
                    settings = self.photoOut.availablePhotoCodecTypes.contains(.hevc)
                        ? AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc]) : AVCapturePhotoSettings()
                    settings.photoQualityPrioritization = safeFallback ? .balanced : self.photoOut.maxPhotoQualityPrioritization
                }
                settings.flashMode = (!safeFallback && flash && self.photoOut.supportedFlashModes.contains(.on)) ? .on : .off
                let maxDims = self.photoOut.maxPhotoDimensions
                if maxDims.width > 0 && maxDims.height > 0 {
                    settings.maxPhotoDimensions = maxDims
                }
                let angle = overrideAngle ?? self.resolvedCaptureAngle(deviceOrientation: deviceOrientation)
                if conn.isVideoRotationAngleSupported(angle) {
                    conn.videoRotationAngle = angle
                }
                if conn.isVideoMirroringSupported {
                    conn.automaticallyAdjustsVideoMirroring = false
                    conn.isVideoMirrored = self.front
                }
                Timing.note("capture shoot angle=\(angle) coordCap=\(self.rotation?.videoRotationAngleForHorizonLevelCapture ?? -1) coordPrev=\(self.rotation?.videoRotationAngleForHorizonLevelPreview ?? -1) devOri=\(deviceOrientation.rawValue) front=\(self.front) raw=\(rawType != nil) fallback=\(safeFallback)")
                self.lock.lock(); self.waiting[settings.uniqueID] = c; self.lock.unlock()
                self.photoOut.capturePhoto(with: settings, delegate: self)
            }
        }
    }

    #if DEBUG
    func debugSnapshot() async -> [String: Any] {
        await withCheckedContinuation { c in
            queue.async {
                let conn = self.videoOut.connection(with: .video)
                let f = self.frame
                c.resume(returning: [
                    "front": self.front,
                    "previewLayerMounted": self.previewLayerMounted,
                    "hasPreviewLayer": self.previewLayer != nil,
                    "interfaceOrientation": self.interfaceOrientation.rawValue,
                    "coordPreviewAngle": self.rotation?.videoRotationAngleForHorizonLevelPreview ?? -1,
                    "coordCaptureAngle": self.rotation?.videoRotationAngleForHorizonLevelCapture ?? -1,
                    "connVideoRotationAngle": conn?.videoRotationAngle ?? -1,
                    "connIsMirrored": conn?.isVideoMirrored ?? false,
                    "frameWidth": Int(f?.extent.width ?? 0),
                    "frameHeight": Int(f?.extent.height ?? 0),
                ])
            }
        }
    }
    #endif

    private func configure() {
        session.beginConfiguration()
        session.sessionPreset = .photo
        videoOut.alwaysDiscardsLateVideoFrames = true
        videoOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        videoOut.setSampleBufferDelegate(self, queue: DispatchQueue(label: "frames"))
        if session.canAddOutput(videoOut) { session.addOutput(videoOut) }
        if session.canAddOutput(photoOut) { session.addOutput(photoOut) }
        photoOut.maxPhotoQualityPrioritization = .quality
        useCamera()
        session.commitConfiguration()
        configured = true
    }

    private func useCamera() {
        let kinds: [AVCaptureDevice.DeviceType] = front ? [.builtInWideAngleCamera]
            : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        guard let device = kinds.lazy.compactMap({ AVCaptureDevice.default($0, for: .video, position: self.front ? .front : .back) }).first,
              let next = try? AVCaptureDeviceInput(device: device) else { return }
        if let input { session.removeInput(input) }
        guard session.canAddInput(next) else { return }
        session.addInput(next)
        input = next
        let k = max(device.displayVideoZoomFactorMultiplier, 0.01)
        lenses = ([1] + device.virtualDeviceSwitchOverVideoZoomFactors.map { Double(truncating: $0) }).map { ($0 * k * 10).rounded() / 10 }
        most = min(device.maxAvailableVideoZoomFactor * k, (lenses.last ?? 1) * 5)
        if (try? device.lockForConfiguration()) != nil {
            let lo = device.minAvailableVideoZoomFactor
            let hi = max(lo, device.maxAvailableVideoZoomFactor)
            device.videoZoomFactor = min(max(1 / k, lo), hi)
            device.unlockForConfiguration()
        }
        let useProRAW = !front && photoOut.isAppleProRAWSupported
        if photoOut.isAppleProRAWSupported { photoOut.isAppleProRAWEnabled = useProRAW }
        let dims = device.activeFormat.supportedMaxPhotoDimensions
        // Cap both ProRAW and HEVC at 12 MP (<= 4032px wide) so 48 MP formats on non-Pro iPhone 15/16/17
        // never trigger AVFoundationErrorDomain -11800 under zoom/flash/memory pressure.
        let chosen = dims.last { $0.width <= 4032 } ?? dims.first ?? dims.last
        if let chosen { photoOut.maxPhotoDimensions = chosen }
        if photoOut.isResponsiveCaptureSupported { photoOut.isResponsiveCaptureEnabled = true }
        if photoOut.isFastCapturePrioritizationSupported { photoOut.isFastCapturePrioritizationEnabled = false }
        rebuildRotationCoordinator(for: device)
        lock.lock(); latest = nil; lock.unlock()
        if bias != 0 || kelvin != nil { settle() }
    }

    private static func standIn() -> CIImage {
        if let path = UserDefaults.standard.string(forKey: "scene"),
           let img = CIImage(contentsOf: URL(fileURLWithPath: path), options: [.applyOrientationProperty: true]) {
            let e = img.extent, w = min(e.width, e.height * 3 / 4), h = w * 4 / 3
            let r = CGRect(x: e.midX - w / 2, y: e.midY - h / 2, width: w, height: h).integral
            return img.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY))
        }
        return CIImage(color: CIColor(red: 0.45, green: 0.45, blue: 0.45)).cropped(to: CGRect(x: 0, y: 0, width: 3024, height: 4032))
    }
}

nonisolated extension Capture: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let px = sampleBuffer.imageBuffer else { return }
        let img = CIImage(cvPixelBuffer: px)
        if !loggedPreviewFrame {
            loggedPreviewFrame = true
            Timing.note("preview frame \(CVPixelBufferGetWidth(px))x\(CVPixelBufferGetHeight(px)) connAngle=\(connection.videoRotationAngle) mirrored=\(connection.isVideoMirrored) front=\(front)")
        }
        lock.lock(); latest = img; lock.unlock()
    }
}

nonisolated extension Capture: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        lock.lock(); let c = waiting.removeValue(forKey: photo.resolvedSettings.uniqueID); lock.unlock()
        guard let data = photo.fileDataRepresentation() else {
            c?.resume(throwing: error ?? CocoaError(.fileReadUnknown))
            return
        }
        if photo.isRawPhoto {
            // Decode 12-bit Bayer RAW / ProRAW off the capture callback queue so rapid shutter taps never hitch
            // live viewfinder frame delivery on A14/iPhone 12.
            DispatchQueue.global(qos: .userInitiated).async {
                if let decoded = Capture.decodeRaw(data) {
                    c?.resume(returning: decoded)
                } else {
                    Task { @MainActor in
                        HalviTelemetry.store.recordError(
                            feature: "raw_decode",
                            domain: "Halvi.Capture",
                            code: "proraw_decode_nil",
                            sample: "CIRAWFilter fallback for \(data.count)B DNG"
                        )
                    }
                    c?.resume(returning: CapturedFrame(linearImage: nil, originalData: data, isLinearRaw: false))
                }
            }
        } else {
            c?.resume(returning: CapturedFrame(linearImage: nil, originalData: data, isLinearRaw: false))
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        // Ensure continuations never leak if FigCapture aborts before didFinishProcessingPhoto fires
        // (e.g. AVFoundationErrorDomain -11800 on rapid taps or session interruption).
        lock.lock(); let c = waiting.removeValue(forKey: resolvedSettings.uniqueID); lock.unlock()
        if let c {
            c.resume(throwing: error ?? CocoaError(.fileReadUnknown))
        }
    }

    /// Decodes Apple ProRAW into a 16-bit floating-point linear HDR CIImage preserving Apple's multi-frame
    /// exposure & shadow reconstruction (matching the live viewfinder brightness while stripping digital oversharpening)
    /// plus a clean Display P3 original for Apple Photos Revert.
    private static func decodeRaw(_ dng: Data) -> CapturedFrame? {
        guard let raw = CIRAWFilter(imageData: dng, identifierHint: UTType.dng.identifier) else { return nil }
        // Ensure DNG EXIF orientation (e.g. .right = 6 for Portrait) is applied if CIRAWFilter left it at .up.
        var dngOriRaw: UInt32 = 1
        if let src = CGImageSourceCreateWithData(dng as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any],
           let rawVal = (props[kCGImagePropertyOrientation as String] as? NSNumber)?.uint32Value
            ?? ((props[kCGImagePropertyTIFFDictionary as String] as? [String: Any])?[kCGImagePropertyTIFFOrientation as String] as? NSNumber)?.uint32Value,
           let parsed = CGImagePropertyOrientation(rawValue: rawVal) {
            dngOriRaw = rawVal
            if raw.orientation == .up && parsed != .up {
                raw.orientation = parsed
            }
        }
        // Apple ProRAW intentionally underexposes linear sensor data ~1.5-2.5 EV to protect highlights and relies
        // on its embedded local tone map to reconstruct scene exposure. Keep ~88% so shadows & midtones match the
        // live viewfinder instead of crushing dark, while preserving gentle filmic highlight headroom.
        if raw.isLocalToneMapSupported { raw.localToneMapAmount = 0.88 }
        if raw.isSharpnessSupported { raw.sharpnessAmount = 0.0 }
        if raw.isDetailSupported { raw.detailAmount = 0.15 }
        if raw.isLuminanceNoiseReductionSupported { raw.luminanceNoiseReductionAmount = 0.45 }
        if raw.isColorNoiseReductionSupported { raw.colorNoiseReductionAmount = 0.90 }
        raw.isGamutMappingEnabled = true
        raw.boostAmount = 1.0
        raw.boostShadowAmount = 0.25
        guard let rawOut = raw.outputImage else { return nil }
        let img = rawOut.transformed(by: CGAffineTransform(translationX: -rawOut.extent.minX, y: -rawOut.extent.minY))
        Timing.note("decodeRaw dngOri=\(dngOriRaw) rawOri=\(raw.orientation.rawValue) out=\(Int(img.extent.width))x\(Int(img.extent.height))")
        guard let original = Studio.encode(img, like: dng) else { return nil }
        return CapturedFrame(linearImage: img, originalData: original, isLinearRaw: true)
    }
}
