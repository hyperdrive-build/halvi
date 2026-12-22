import CoreMotion
import SwiftUI

/// Dual-mode optical level on the viewfinder card:
/// 1. Upright/horizon mode: short horizon line between two fixed edge ticks that joins into one yellow bar within 1° of level.
/// 2. Flat-lay overhead mode (`|g.z| >= 0.85`): dual center crosshairs (`+` white fixed, `+` moving amber) that snap aligned
///    when the iPhone is held dead-flat over a table or food shot.
/// Reads device gravity (no permission needed). Simulator honors `-tilt <degrees>` and `-flatlay` launch args.
struct Level: View {
    let width: Double
    var showHorizon: Bool = true
    var showFlatLayCrosshair: Bool = true
    @State private var roll: Double?
    @State private var flatOffset: CGSize?
    private static let motion = CMMotionManager()

    var body: some View {
        ZStack {
            if showHorizon, let roll {
                let nearest = (roll / 90).rounded() * 90
                let off = roll - nearest
                let isLevel = abs(off) < 1
                let colour = isLevel ? Color.yellow : Color.white
                ZStack {
                    HStack(spacing: 0) {
                        Capsule().fill(colour).frame(width: width * 0.12, height: 1.5)
                        Spacer(minLength: 0)
                        Capsule().fill(colour).frame(width: width * 0.12, height: 1.5)
                    }
                    .frame(width: width * (isLevel ? 0.62 : 0.74))
                    Capsule().fill(colour).frame(width: width * 0.38, height: 1.5)
                        .rotationEffect(.degrees(isLevel ? 0 : -off))
                }
                .rotationEffect(.degrees(-nearest))
                .shadow(color: .black.opacity(0.35), radius: 2)
                .animation(.easeOut(duration: 0.15), value: isLevel)
                .accessibilityElement()
                .accessibilityIdentifier("card level")
                .accessibilityValue(isLevel ? "level" : String(format: "tilted %.0f°", off))
            }

            if showFlatLayCrosshair, let flatOffset {
                let dist = hypot(flatOffset.width, flatOffset.height)
                let isFlat = dist < 3.0
                ZStack {
                    crosshair(color: isFlat ? Color.yellow : Color.white.opacity(0.92), arm: 28)
                    crosshair(color: isFlat ? Color.yellow : Color.tungsten, arm: 28)
                        .offset(x: isFlat ? 0 : flatOffset.width, y: isFlat ? 0 : flatOffset.height)
                }
                .shadow(color: .black.opacity(0.45), radius: 2)
                .animation(.easeOut(duration: 0.12), value: isFlat)
                .accessibilityElement()
                .accessibilityIdentifier("card flatlay level")
                .accessibilityValue(isFlat ? "flat" : "tilted")
            }
        }
        .allowsHitTesting(false)
        .onAppear(perform: start)
        .onDisappear { Level.motion.stopDeviceMotionUpdates() }
    }

    private func crosshair(color: Color, arm: CGFloat) -> some View {
        ZStack {
            Capsule().fill(color).frame(width: arm, height: 1.6)
            Capsule().fill(color).frame(width: 1.6, height: arm)
        }
    }

    private func start() {
        if Capture.simulated {
            if ProcessInfo.processInfo.arguments.contains("-flatlay") {
                roll = nil
                flatOffset = CGSize(width: 4, height: -3)
            } else {
                flatOffset = nil
                roll = UserDefaults.standard.object(forKey: "tilt") == nil ? 0 : UserDefaults.standard.double(forKey: "tilt")
            }
            return
        }
        let m = Level.motion
        guard m.isDeviceMotionAvailable else { return }
        m.deviceMotionUpdateInterval = 1.0 / 30
        m.startDeviceMotionUpdates(to: .main) { data, _ in
            guard let g = data?.gravity else { return }
            MainActor.assumeIsolated { feel(g) }
        }
    }

    private func feel(_ g: CMAcceleration) {
        if abs(g.z) >= 0.85 {
            roll = nil
            let maxShift = min(width * 0.14, 42)
            let target = CGSize(
                width: max(-maxShift, min(maxShift, g.x * maxShift * 3.2)),
                height: max(-maxShift, min(maxShift, -g.y * maxShift * 3.2))
            )
            if let cur = flatOffset {
                flatOffset = CGSize(
                    width: cur.width + (target.width - cur.width) * 0.3,
                    height: cur.height + (target.height - cur.height) * 0.3
                )
            } else {
                flatOffset = target
            }
            return
        }
        flatOffset = nil
        let now = atan2(g.x, -g.y) * 180 / .pi
        guard let was = roll else { roll = now; return }
        var step = now - was
        if step > 180 { step -= 360 } else if step < -180 { step += 360 }
        roll = was + step * 0.3
    }
}
