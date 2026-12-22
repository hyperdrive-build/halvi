import CoreImage
import CoreImage.CIFilterBuiltins
import MetalKit
import SwiftUI

/// The live view through the camera's look, drawn with Metal at adaptive 60fps (stepping to 30fps under thermal
/// load or Low Power Mode). Capped at 2x scale (~2.25x fewer pixels than 3x native on A14/iPhone 12) and uses a
/// single colour-cube pass per frame while saved captures stay full-resolution 16-bit RAW.
struct Viewfinder: UIViewRepresentable {
    let source: @Sendable () -> CIImage?
    let look: Look
    let stamp: Bool
    let share: (short: Double, long: Double)
    var fill = false
    var aspectFill = false
    var paused = false
    var onAmbient: (@MainActor @Sendable (Double, Double, Double) -> Void)? = nil
    var onPreviewLayer: (@MainActor (CALayer, UIInterfaceOrientation) -> Void)? = nil

    private final class CappedMTKView: MTKView {
        var onLayerAttached: ((CALayer, UIInterfaceOrientation) -> Void)?
        var requestedPaused = false

        override init(frame frameRect: CGRect, device: (any MTLDevice)?) {
            super.init(frame: frameRect, device: device)
            installLifecycleObservers()
        }

        required init(coder: NSCoder) {
            super.init(coder: coder)
            installLifecycleObservers()
        }

        private func installLifecycleObservers() {
            let nc = NotificationCenter.default
            nc.addObserver(self, selector: #selector(handlePauseForBackground), name: UIApplication.willResignActiveNotification, object: nil)
            nc.addObserver(self, selector: #selector(handlePauseForBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
            nc.addObserver(self, selector: #selector(handleBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        }

        @objc private func handlePauseForBackground() {
            isPaused = true
        }

        @objc private func handleBecomeActive() {
            isPaused = requestedPaused
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            notifyLayer()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let scale = min(window?.screen.scale ?? contentScaleFactor, 2.0)
            if contentScaleFactor != scale { contentScaleFactor = scale }
            let want = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
            if drawableSize != want, want.width > 0, want.height > 0 {
                drawableSize = want
                if !isPaused, window != nil, UIApplication.shared.applicationState == .active { draw() }
            }
            notifyLayer()
        }

        private func notifyLayer() {
            guard let scene = window?.windowScene else { return }
            let ori: UIInterfaceOrientation
            if #available(iOS 26.0, *) {
                ori = scene.effectiveGeometry.interfaceOrientation
            } else {
                ori = scene.interfaceOrientation
            }
            onLayerAttached?(layer, ori)
        }
    }

    func makeUIView(context: Context) -> MTKView {
        let v = CappedMTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        v.autoResizeDrawable = false
        v.framebufferOnly = false
        v.colorPixelFormat = .bgra8Unorm
        if let metalLayer = v.layer as? CAMetalLayer {
            metalLayer.colorspace = Darkroom.space
            metalLayer.presentsWithTransaction = true
        }
        v.contentScaleFactor = 2.0
        v.preferredFramesPerSecond = Self.targetFPS()
        v.requestedPaused = paused
        v.isPaused = paused || UIApplication.shared.applicationState != .active
        v.isOpaque = true
        v.backgroundColor = .black
        v.layer.backgroundColor = UIColor.black.cgColor
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        v.delegate = context.coordinator
        v.onLayerAttached = onPreviewLayer
        context.coordinator.queue = v.device?.makeCommandQueue()
        return v
    }

    func updateUIView(_ v: MTKView, context: Context) {
        if let capped = v as? CappedMTKView {
            capped.onLayerAttached = onPreviewLayer
            capped.requestedPaused = paused
        }
        let geometryChanged =
            context.coordinator.share.short != share.short ||
            context.coordinator.share.long != share.long ||
            context.coordinator.fill != fill ||
            context.coordinator.aspectFill != aspectFill ||
            context.coordinator.look != look
        context.coordinator.source = source
        context.coordinator.look = look
        context.coordinator.stamp = stamp
        context.coordinator.share = share
        context.coordinator.fill = fill
        context.coordinator.aspectFill = aspectFill
        context.coordinator.onAmbient = onAmbient
        let wantFPS = Self.targetFPS()
        if v.preferredFramesPerSecond != wantFPS { v.preferredFramesPerSecond = wantFPS }
        let effectivePaused = paused || UIApplication.shared.applicationState != .active
        if v.isPaused != effectivePaused { v.isPaused = effectivePaused }
        if geometryChanged, !effectivePaused, v.window != nil, v.drawableSize.width > 0, v.drawableSize.height > 0 {
            v.draw()
        }
    }

    private static func targetFPS() -> Int {
        let info = ProcessInfo.processInfo
        if info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical {
            return 30
        }
        return 60
    }

    func makeCoordinator() -> Drawer { Drawer(source: source, look: look) }

    final class Drawer: NSObject, MTKViewDelegate {
        var source: @Sendable () -> CIImage?
        var look: Look
        var stamp = true
        var share = (short: 1.0, long: 1.0)
        var fill = false
        var aspectFill = false
        var onAmbient: (@MainActor @Sendable (Double, Double, Double) -> Void)?
        var queue: MTLCommandQueue?
        nonisolated private final class GPUStats: @unchecked Sendable {
            private let lock = NSLock()
            private var totalMs = 0.0
            private var samples = 0
            private var peakMs = 0.0

            func record(_ ms: Double) {
                lock.lock()
                totalMs += ms
                samples += 1
                if ms > peakMs { peakMs = ms }
                lock.unlock()
            }

            func drain() -> (avg: Double, peak: Double) {
                lock.lock()
                let avg = samples > 0 ? totalMs / Double(samples) : 0
                let peak = peakMs
                totalMs = 0; samples = 0; peakMs = 0
                lock.unlock()
                return (avg, peak)
            }
        }

        private var tick: UInt64 = 0
        private var since = Date(), frames = 0
        private let stats = GPUStats()
        private let room = DispatchSemaphore(value: 2)

        init(source: @escaping @Sendable () -> CIImage?, look: Look) { self.source = source; self.look = look }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            // Guard against iOS BackgroundExecutionNotPermitted GPU crashes during app switcher / lock transitions.
            guard UIApplication.shared.applicationState == .active, view.window != nil else { return }
            guard room.wait(timeout: .now()) == .success else { return }
            let size = view.drawableSize
            guard size.width > 0, size.height > 0, let frame = source(),
                  !frame.extent.isEmpty, !frame.extent.isInfinite, frame.extent.width >= 1, frame.extent.height >= 1,
                  let drawable = view.currentDrawable,
                  let buffer = queue?.makeCommandBuffer() else { room.signal(); return }
            tick &+= 1
            let dr = Darkroom.shared
            let fe = frame.extent, upright = fe.width <= fe.height
            let cutW = fe.width * (upright ? share.short : share.long)
            let cutH = fe.height * (upright ? share.long : share.short)
            let k: Double
            if aspectFill {
                // Hardware camera LCD aperture: fill 100% edge-to-edge with zero black pillarbox/letterbox bars
                k = max(size.width / max(cutW, 1), size.height / max(cutH, 1))
            } else if fill {
                k = min(size.width / max(cutW, 1), size.height / max(cutH, 1))
            } else {
                k = max(size.width / fe.width, size.height / fe.height)
            }
            let scene = frame.transformed(by: CGAffineTransform(translationX: -frame.extent.minX, y: -frame.extent.minY))
                .transformed(by: CGAffineTransform(scaleX: min(1, k), y: min(1, k)))
            let cut = aspectFill ? scene : Framing.cut(scene, share)
            var lit = dr.develop(cut, look, Shot(seed: tick, date: Date(), stamp: stamp, preview: true, grain: 0.85))
            let e = scene.extent
            let rest = max(1, k)
            let img: CIImage
            if aspectFill {
                let s = max(size.width / max(lit.extent.width, 1), size.height / max(lit.extent.height, 1))
                img = lit.transformed(by: CGAffineTransform(scaleX: s, y: s))
            } else if fill {
                // Full-screen mode fills the card cleanly with the developed look crop (same path on hardware & Simulator).
                let litAspect = lit.extent.width / max(lit.extent.height, 1)
                let viewAspect = size.width / max(size.height, 1)
                let s = abs(litAspect - viewAspect) < 0.05
                    ? max(size.width / max(lit.extent.width, 1), size.height / max(lit.extent.height, 1))
                    : min(size.width / max(lit.extent.width, 1), size.height / max(lit.extent.height, 1))
                img = lit.transformed(by: CGAffineTransform(scaleX: s, y: s))
            } else {
                // Rangefinder brightline perimeter: dim the raw outer frame directly instead of running a second
                // full-frame 33^3 color-cube pass (cuts live viewfinder GPU bandwidth ~45% on iPhone 12 A14).
                lit = lit.transformed(by: CGAffineTransform(translationX: e.midX - lit.extent.midX, y: e.midY - lit.extent.midY))
                let dim = CIFilter.colorMatrix()
                dim.inputImage = scene
                dim.rVector = CIVector(x: 0.42, y: 0, z: 0, w: 0)
                dim.gVector = CIVector(x: 0, y: 0.42, z: 0, w: 0)
                dim.bVector = CIVector(x: 0, y: 0, z: 0.42, w: 0)
                img = lit.composited(over: (dim.outputImage ?? scene).cropped(to: e)).transformed(by: CGAffineTransform(scaleX: rest, y: rest))
            }
            let placed = img.transformed(by: CGAffineTransform(translationX: (size.width - img.extent.width) / 2 - img.extent.minX,
                                                                y: (size.height - img.extent.height) / 2 - img.extent.minY))
            let dest = CIRenderDestination(mtlTexture: drawable.texture, commandBuffer: buffer)
            dest.isFlipped = true
            dest.colorSpace = Darkroom.space
            _ = try? dr.context.startTask(toRender: placed.composited(over: CIImage(color: .black)), from: CGRect(origin: .zero, size: size), to: dest, at: .zero)
            // Sample lightweight 4Hz outdoor ambient scene color off the main thread for hardware metal specular sheen.
            // Use a dedicated CPU CIContext so a delayed background tick can never trigger Metal BackgroundExecutionNotPermitted.
            if tick % 15 == 0, let onAmbient {
                let sampleSrc = scene
                let sampleExtent = sampleSrc.extent
                if !sampleExtent.isEmpty, sampleExtent.width >= 1, sampleExtent.height >= 1 {
                    DispatchQueue.global(qos: .utility).async {
                        let sx = min(1.0, 16.0 / max(sampleExtent.width, 1))
                        let sy = min(1.0, 16.0 / max(sampleExtent.height, 1))
                        let tiny = sampleSrc.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
                        let avg = CIFilter.areaAverage()
                        avg.inputImage = tiny
                        avg.extent = tiny.extent
                        guard let out = avg.outputImage else { return }
                        var px = [UInt8](repeating: 0, count: 4)
                        Darkroom.shared.cpuContext.render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: Darkroom.srgb)
                        let r = Double(px[0]) / 255.0, g = Double(px[1]) / 255.0, b = Double(px[2]) / 255.0
                        Task { @MainActor in onAmbient(r, g, b) }
                    }
                }
            }
            let syncTransaction = (view.layer as? CAMetalLayer)?.presentsWithTransaction == true
            if !syncTransaction {
                buffer.present(drawable)
            }
            let measureGPU = Timing.on
            let stats = self.stats
            buffer.addCompletedHandler { [room, stats] cb in
                room.signal()
                guard measureGPU, cb.gpuEndTime > cb.gpuStartTime else { return }
                stats.record((cb.gpuEndTime - cb.gpuStartTime) * 1000.0)
            }
            buffer.commit()
            if syncTransaction {
                buffer.waitUntilScheduled()
                drawable.present()
            }
            frames += 1
            let elapsed = Date().timeIntervalSince(since)
            if Timing.on, elapsed >= 3.0 {
                let s = stats.drain()
                Timing.note(String(format: "viewfinder %@ %.1f fps | gpu avg %.2fms peak %.2fms at %.0fx%.0f",
                                   look.id, Double(frames) / elapsed, s.avg, s.peak, size.width, size.height))
                since = Date(); frames = 0
            }
        }
    }
}
