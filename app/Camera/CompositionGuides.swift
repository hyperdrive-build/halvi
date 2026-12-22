import SwiftUI
import UIKit

/// Live viewfinder composition guides modeled on real photographer framing rules:
/// crisp geometric subject zones, recommended focal length, translucent Ghost Example
/// photo overlay with adjustable opacity, favorites, and a 4-step shooting checklist card.
struct CompositionGuide: Identifiable, Hashable {
    struct Step: Hashable {
        let number: Int
        let title: String
        let detail: String
    }

    enum Pattern: Hashable {
        case portraitFull
        case twoThirds
        case oneThirdSky
        case onePointCafe
        case twoPointDiagonal
        case halfVertical
        case centerCorner
        case lLine
        case triangleFood
        case topFlatLay
        case leadingPath
        case frameInFrame
    }

    let id: String
    let shortName: String
    let title: String
    let category: String
    let recommendedFocalMM: Double
    let isFree: Bool
    let prefersFlatLayLevel: Bool
    let pattern: Pattern
    let exampleResources: [String]
    let steps: [Step]

    var thumbnailResource: String { exampleResources.first ?? "card-compact" }

    static let all: [CompositionGuide] = [
        CompositionGuide(
            id: "portrait-full",
            shortName: "Portrait",
            title: "Portrait Full",
            category: "Portrait",
            recommendedFocalMM: 50,
            isFree: true,
            prefersFlatLayLevel: false,
            pattern: .portraitFull,
            exampleResources: ["card-square", "card-halfframe"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Hold at chest to waist level for balanced posture"),
                Step(number: 2, title: "50mm Focal", detail: "Shoot at 50mm (2×) for natural body proportions"),
                Step(number: 3, title: "2–3m Distance", detail: "Step back so head-to-toe sits inside the capsule"),
                Step(number: 4, title: "Floor & Headroom", detail: "Rest feet near the bottom edge with space overhead"),
            ]
        ),
        CompositionGuide(
            id: "two-thirds",
            shortName: "2/3 Split",
            title: "2/3 Horizon Split",
            category: "Landscape",
            recommendedFocalMM: 50,
            isFree: true,
            prefersFlatLayLevel: false,
            pattern: .twoThirds,
            exampleResources: ["card-expired", "card-slide"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Hold at eye level and keep the horizon flat"),
                Step(number: 2, title: "50mm Focal", detail: "Shoot at 50mm (2×) to compress foreground and skyline"),
                Step(number: 3, title: "3m+ Distance", detail: "Give foreground paths or water the lower two-thirds"),
                Step(number: 4, title: "Horizon Line", detail: "Align the horizon cleanly to the upper-third seam"),
            ]
        ),
        CompositionGuide(
            id: "one-third-sky",
            shortName: "1/3 Sky",
            title: "1/3 Sky Horizon",
            category: "Landscape",
            recommendedFocalMM: 24,
            isFree: true,
            prefersFlatLayLevel: false,
            pattern: .oneThirdSky,
            exampleResources: ["card-slide", "card-mono"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Shoot at eye level or tilted slightly upward"),
                Step(number: 2, title: "24mm Focal", detail: "Wide 24mm (1×) opens dramatic clouds and coastlines"),
                Step(number: 3, title: "Open Sky", detail: "Best when clouds, sunset light, or architecture lead"),
                Step(number: 4, title: "Low Horizon", detail: "Anchor land or ocean inside the lower third box"),
            ]
        ),
        CompositionGuide(
            id: "one-point-cafe",
            shortName: "1 Point",
            title: "1-Point Café Focus",
            category: "Café & Food",
            recommendedFocalMM: 50,
            isFree: true,
            prefersFlatLayLevel: false,
            pattern: .onePointCafe,
            exampleResources: ["card-disposable", "card-instant"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Angle 45° downward across the café table"),
                Step(number: 2, title: "50mm Focal", detail: "Use 50mm to keep the rim of the cup round."),
                Step(number: 3, title: "50cm Distance", detail: "Shoot from comfortable arm's length"),
                Step(number: 4, title: "Vertex Anchor", detail: "Place the coffee cup rim inside the upper-right circle"),
            ]
        ),
        CompositionGuide(
            id: "two-point-diagonal",
            shortName: "2 Point",
            title: "2-Point Diagonal",
            category: "Scene",
            recommendedFocalMM: 70,
            isFree: true,
            prefersFlatLayLevel: false,
            pattern: .twoPointDiagonal,
            exampleResources: ["card-cine", "card-expired"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Hold at eye level or a gentle high angle"),
                Step(number: 2, title: "Telephoto Zoom", detail: "Zoom to 70mm+ (3×) to pull near and far layers close"),
                Step(number: 3, title: "Pair Subjects", detail: "Balance a foreground subject with sun, moon, or signage"),
                Step(number: 4, title: "Opposite Nodes", detail: "Lock each point inside the opposing diagonal circles"),
            ]
        ),
        CompositionGuide(
            id: "half-vertical",
            shortName: "1/2 Vert",
            title: "1/2 Vertical Split",
            category: "Street",
            recommendedFocalMM: 35,
            isFree: true,
            prefersFlatLayLevel: false,
            pattern: .halfVertical,
            exampleResources: ["card-compact", "card-halfframe"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Set the camera straight at eye level"),
                Step(number: 2, title: "35mm Focal", detail: "Shoot at 35mm (1.5×) so vertical walls stay straight"),
                Step(number: 3, title: "3m+ Distance", detail: "Stay at least 3m back from the architectural split"),
                Step(number: 4, title: "Center Seam", detail: "Align a pillar, doorway, or wall corner to the center line"),
            ]
        ),
        CompositionGuide(
            id: "center-corner",
            shortName: "Center",
            title: "Center Corner",
            category: "Café & Food",
            recommendedFocalMM: 35,
            isFree: true,
            prefersFlatLayLevel: false,
            pattern: .centerCorner,
            exampleResources: ["card-instant", "card-disposable"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Tilt 35°–45° toward the table corner"),
                Step(number: 2, title: "35mm Focal", detail: "35mm (1.5×) balances clean geometry and room context"),
                Step(number: 3, title: "Corner Frame", detail: "Line the table corner symmetrically along the dashed peak"),
                Step(number: 4, title: "Center Hero", detail: "Seat your main glass or subject squarely in the center box"),
            ]
        ),
        CompositionGuide(
            id: "l-line",
            shortName: "L Line",
            title: "L-Line Tabletop",
            category: "Café & Food",
            recommendedFocalMM: 50,
            isFree: true,
            prefersFlatLayLevel: false,
            pattern: .lLine,
            exampleResources: ["card-disposable", "card-compact"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Hold at a natural 45° seated table angle"),
                Step(number: 2, title: "50mm Focal", detail: "50mm (2×) layers tall drinks cleanly behind plates"),
                Step(number: 3, title: "Mix Heights", detail: "Pair a tall iced glass on the right with a low plate left"),
                Step(number: 4, title: "L Balance", detail: "Match the glass to the vertical oval and dish to bottom-left"),
            ]
        ),
        CompositionGuide(
            id: "triangle-food",
            shortName: "Triangle",
            title: "Triangle Still Life",
            category: "Café & Food",
            recommendedFocalMM: 50,
            isFree: false,
            prefersFlatLayLevel: true,
            pattern: .triangleFood,
            exampleResources: ["card-disposable", "card-instant"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Hold at 45°–60° high angle above the spread"),
                Step(number: 2, title: "50mm Focal", detail: "50mm (2×) keeps rims and plates undistorted"),
                Step(number: 3, title: "Rule of Three", detail: "Group three pieces — two drinks and one dessert or dish"),
                Step(number: 4, title: "Three Vertices", detail: "Drop each piece into one of the three triangle circles"),
            ]
        ),
        CompositionGuide(
            id: "top-flatlay",
            shortName: "Top Flat",
            title: "Top-Down Flat-Lay",
            category: "Café & Food",
            recommendedFocalMM: 35,
            isFree: false,
            prefersFlatLayLevel: true,
            pattern: .topFlatLay,
            exampleResources: ["card-disposable", "card-compact"],
            steps: [
                Step(number: 1, title: "90° Overhead", detail: "Point straight down until the center crosshair turns gold"),
                Step(number: 2, title: "35mm Focal", detail: "35mm (1.5×) prevents leaning cup walls at the edges"),
                Step(number: 3, title: "Avoid Shadows", detail: "Angle your body opposite the window light"),
                Step(number: 4, title: "Hero & Accents", detail: "Center the main plate in the ring, cutlery on the corners"),
            ]
        ),
        CompositionGuide(
            id: "leading-path",
            shortName: "Leading",
            title: "Leading Perspective",
            category: "Street",
            recommendedFocalMM: 24,
            isFree: false,
            prefersFlatLayLevel: false,
            pattern: .leadingPath,
            exampleResources: ["card-digicam", "card-compact"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Lower slightly to chest height to amplify depth"),
                Step(number: 2, title: "24mm Focal", detail: "Wide 24mm (1×) accentuates converging rails and streets"),
                Step(number: 3, title: "Center Axis", detail: "Stand centered on the sidewalk, track, or corridor"),
                Step(number: 4, title: "Vanishing Node", detail: "Aim the converging lines into the upper vanishing circle"),
            ]
        ),
        CompositionGuide(
            id: "frame-in-frame",
            shortName: "Portal",
            title: "Frame Within Frame",
            category: "Architecture",
            recommendedFocalMM: 35,
            isFree: false,
            prefersFlatLayLevel: false,
            pattern: .frameInFrame,
            exampleResources: ["card-toy", "card-cine"],
            steps: [
                Step(number: 1, title: "Camera Height", detail: "Eye level, squared flat to the doorway or arch"),
                Step(number: 2, title: "35mm Focal", detail: "35mm (1.5×) keeps architectural verticals crisp"),
                Step(number: 3, title: "Natural Border", detail: "Shoot through an archway, window, or overhanging trees"),
                Step(number: 4, title: "Nested Subject", detail: "Align the opening to the inner frame and center the hero"),
            ]
        ),
    ]

    static func byID(_ id: String) -> CompositionGuide? {
        all.first { $0.id == id }
    }
}

/// Thread-safe cache for bundled HEIC reference photographs used in Composition Guide thumbnails,
/// translucent Ghost Example overlays, and the (i) Guide Lesson sheet (zero extra bundle bloat).
enum GuidePhotoCache {
    @MainActor private static var images: [String: UIImage] = [:]

    @MainActor
    static func image(named resource: String) -> UIImage? {
        if let hit = images[resource] { return hit }
        guard let path = Bundle.main.path(forResource: resource, ofType: "heic"),
              let img = UIImage(contentsOfFile: path) else { return nil }
        images[resource] = img
        return img
    }
}

/// Vector renderer for every CompositionGuide pattern — scales proportionally into any
/// viewfinder frame (`3:2`, `4:3`, `1:1`, `1.85:1`, portrait, landscape, or miniature thumbnail).
struct CompositionPatternCanvas: View {
    let pattern: CompositionGuide.Pattern
    var miniature: Bool = false

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let baseStroke: CGFloat = miniature ? 1.15 : 1.75
            let hairline: CGFloat = miniature ? 0.55 : 0.75
            let dash: [CGFloat] = miniature ? [3, 2.5] : [6, 5]

            // Subtle 3x3 rule-of-thirds backing grid
            var gridPath = Path()
            for i in 1...2 {
                let x = w * CGFloat(i) / 3
                let y = h * CGFloat(i) / 3
                gridPath.move(to: CGPoint(x: x, y: 0))
                gridPath.addLine(to: CGPoint(x: x, y: h))
                gridPath.move(to: CGPoint(x: 0, y: y))
                gridPath.addLine(to: CGPoint(x: w, y: y))
            }
            ctx.stroke(gridPath, with: .color(.white.opacity(miniature ? 0.30 : 0.32)), lineWidth: hairline)

            let solidStyle = StrokeStyle(lineWidth: baseStroke, lineCap: .round, lineJoin: .round)
            let dashedStyle = StrokeStyle(lineWidth: baseStroke, lineCap: .round, lineJoin: .round, dash: dash)
            let guideColor = Color.white.opacity(miniature ? 0.90 : 0.92)
            let secondaryColor = Color.white.opacity(miniature ? 0.65 : 0.70)

            func circle(cx: CGFloat, cy: CGFloat, radiusFrac: CGFloat, dashed: Bool) {
                let r = min(w, h) * radiusFrac
                let rect = CGRect(x: w * cx - r, y: h * cy - r, width: r * 2, height: r * 2)
                ctx.stroke(Path(ellipseIn: rect), with: .color(guideColor), style: dashed ? dashedStyle : solidStyle)
            }

            switch pattern {
            case .portraitFull:
                let capW = w * 0.34
                let capH = h * 0.64
                let rect = CGRect(x: (w - capW) / 2, y: h * 0.31, width: capW, height: capH)
                let cr = min(capW * 0.28, miniature ? 7 : 22)
                ctx.stroke(Path(roundedRect: rect, cornerRadius: cr), with: .color(guideColor), style: solidStyle)
                var headLine = Path()
                headLine.move(to: CGPoint(x: rect.minX + capW * 0.18, y: rect.minY + capH * 0.16))
                headLine.addLine(to: CGPoint(x: rect.maxX - capW * 0.18, y: rect.minY + capH * 0.16))
                ctx.stroke(headLine, with: .color(secondaryColor), style: dashedStyle)

            case .twoThirds:
                let pad = min(w, h) * 0.035
                let topRect = CGRect(x: pad, y: pad, width: w - pad * 2, height: h / 3 - pad * 1.5)
                let botRect = CGRect(x: pad, y: h / 3 + pad * 0.5, width: w - pad * 2, height: h * 2 / 3 - pad * 1.5)
                let cr: CGFloat = miniature ? 4 : 14
                ctx.stroke(Path(roundedRect: topRect, cornerRadius: cr), with: .color(secondaryColor), style: dashedStyle)
                ctx.stroke(Path(roundedRect: botRect, cornerRadius: cr), with: .color(guideColor), style: dashedStyle)

            case .oneThirdSky:
                let pad = min(w, h) * 0.035
                let topRect = CGRect(x: pad, y: pad, width: w - pad * 2, height: h * 2 / 3 - pad * 1.5)
                let botRect = CGRect(x: pad, y: h * 2 / 3 + pad * 0.5, width: w - pad * 2, height: h / 3 - pad * 1.5)
                let cr: CGFloat = miniature ? 4 : 14
                ctx.stroke(Path(roundedRect: topRect, cornerRadius: cr), with: .color(guideColor), style: dashedStyle)
                ctx.stroke(Path(roundedRect: botRect, cornerRadius: cr), with: .color(secondaryColor), style: dashedStyle)

            case .onePointCafe:
                circle(cx: 0.667, cy: 0.333, radiusFrac: 0.19, dashed: true)

            case .twoPointDiagonal:
                let p1 = CGPoint(x: w * 0.333, y: h * 0.333)
                let p2 = CGPoint(x: w * 0.667, y: h * 0.667)
                var link = Path()
                link.move(to: p1)
                link.addLine(to: p2)
                ctx.stroke(link, with: .color(secondaryColor), lineWidth: hairline)
                circle(cx: 0.333, cy: 0.333, radiusFrac: 0.17, dashed: true)
                circle(cx: 0.667, cy: 0.667, radiusFrac: 0.17, dashed: true)

            case .halfVertical:
                let pad = min(w, h) * 0.035
                let gap = min(w, h) * 0.025
                let halfW = (w - pad * 2 - gap) / 2
                let cr: CGFloat = miniature ? 4 : 16
                let leftR = CGRect(x: pad, y: pad, width: halfW, height: h - pad * 2)
                let rightR = CGRect(x: pad + halfW + gap, y: pad, width: halfW, height: h - pad * 2)
                ctx.stroke(Path(roundedRect: leftR, cornerRadius: cr), with: .color(guideColor), style: solidStyle)
                ctx.stroke(Path(roundedRect: rightR, cornerRadius: cr), with: .color(guideColor), style: solidStyle)

            case .centerCorner:
                var roof = Path()
                roof.move(to: CGPoint(x: 0, y: h * 0.44))
                roof.addLine(to: CGPoint(x: w * 0.50, y: h * 0.22))
                roof.addLine(to: CGPoint(x: w, y: h * 0.44))
                ctx.stroke(roof, with: .color(guideColor), style: dashedStyle)
                let boxW = w * 0.34
                let boxH = h * 0.36
                let box = CGRect(x: (w - boxW) / 2, y: (h - boxH) / 2 + h * 0.04, width: boxW, height: boxH)
                ctx.stroke(Path(roundedRect: box, cornerRadius: miniature ? 3 : 10), with: .color(guideColor), style: dashedStyle)

            case .lLine:
                let tallRect = CGRect(x: w * 0.56, y: h * 0.16, width: w * 0.28, height: h * 0.54)
                ctx.stroke(Path(ellipseIn: tallRect), with: .color(guideColor), style: solidStyle)
                let dishRect = CGRect(x: w * 0.15, y: h * 0.54, width: w * 0.44, height: h * 0.26)
                ctx.stroke(Path(ellipseIn: dishRect), with: .color(guideColor), style: dashedStyle)

            case .triangleFood:
                let a = CGPoint(x: w * 0.68, y: h * 0.28)
                let b = CGPoint(x: w * 0.27, y: h * 0.54)
                let c = CGPoint(x: w * 0.64, y: h * 0.72)
                var tri = Path()
                tri.move(to: a); tri.addLine(to: b); tri.addLine(to: c); tri.closeSubpath()
                ctx.stroke(tri, with: .color(secondaryColor), style: solidStyle)
                circle(cx: 0.68, cy: 0.28, radiusFrac: 0.15, dashed: false)
                circle(cx: 0.27, cy: 0.54, radiusFrac: 0.15, dashed: false)
                circle(cx: 0.64, cy: 0.72, radiusFrac: 0.12, dashed: false)

            case .topFlatLay:
                circle(cx: 0.50, cy: 0.50, radiusFrac: 0.28, dashed: false)
                circle(cx: 0.22, cy: 0.22, radiusFrac: 0.11, dashed: true)
                circle(cx: 0.78, cy: 0.78, radiusFrac: 0.11, dashed: true)

            case .leadingPath:
                let vp = CGPoint(x: w * 0.50, y: h * 0.34)
                var rays = Path()
                rays.move(to: CGPoint(x: 0, y: h)); rays.addLine(to: vp)
                rays.move(to: CGPoint(x: w, y: h)); rays.addLine(to: vp)
                rays.move(to: CGPoint(x: w * 0.22, y: h)); rays.addLine(to: vp)
                rays.move(to: CGPoint(x: w * 0.78, y: h)); rays.addLine(to: vp)
                ctx.stroke(rays, with: .color(secondaryColor), style: dashedStyle)
                circle(cx: 0.50, cy: 0.34, radiusFrac: 0.12, dashed: false)

            case .frameInFrame:
                let outer = CGRect(x: w * 0.14, y: h * 0.13, width: w * 0.72, height: h * 0.74)
                ctx.stroke(Path(roundedRect: outer, cornerRadius: miniature ? 4 : 16), with: .color(guideColor), style: dashedStyle)
                circle(cx: 0.50, cy: 0.52, radiusFrac: 0.13, dashed: true)
            }
        }
        .shadow(color: .black.opacity(0.45), radius: miniature ? 1 : 2)
        .allowsHitTesting(false)
    }
}

/// Live viewfinder overlay combining the translucent Ghost Example photo (when enabled) and
/// the crisp vector composition geometry. Strictly visual — never burned into saved photos.
struct CompositionOverlayView: View {
    let guide: CompositionGuide
    let ghostExampleIndex: Int?
    let ghostOpacity: Double

    var body: some View {
        Color.clear
            .overlay {
                if let idx = ghostExampleIndex,
                   guide.exampleResources.indices.contains(idx),
                   let img = GuidePhotoCache.image(named: guide.exampleResources[idx]) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .opacity(ghostOpacity)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .clipped()
            .overlay {
                CompositionPatternCanvas(pattern: guide.pattern, miniature: false)
            }
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityIdentifier("composition overlay")
            .accessibilityLabel(guide.title)
    }
}

/// Compact dual-capsule bar hovering inside the bottom of the viewfinder while the Guides drawer is open:
/// Left pill: Ghost Example selector (`× 1 2`). Right pill: opacity stepper (`− 45% +`).
struct CompositionGhostBar: View {
    let exampleCount: Int
    @Binding var selectedExample: Int?
    @Binding var opacity: Double

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selectedExample = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(selectedExample == nil ? .black : .white.opacity(0.85))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(selectedExample == nil ? Color.tungsten : Color.clear))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("ghost example off")
                .accessibilityLabel("Ghost example off")

                ForEach(0..<exampleCount, id: \.self) { i in
                    let on = selectedExample == i
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { selectedExample = i }
                    } label: {
                        Text("\(i + 1)")
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(on ? .black : .white.opacity(0.88))
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(on ? Color.tungsten : Color.clear))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("ghost example \(i + 1)")
                    .accessibilityLabel("Ghost example \(i + 1)")
                }
            }
            .padding(.trailing, 4)
            .frame(height: 44)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.76))
                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
            )

            HStack(spacing: 2) {
                Button {
                    opacity = max(0.15, (opacity - 0.10).rounded(toPlaces: 2))
                    if selectedExample == nil && exampleCount > 0 { selectedExample = 0 }
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(opacity <= 0.16 ? 0.35 : 0.9))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Decrease ghost opacity")

                HStack(spacing: 4) {
                    Text("\(Int((opacity * 100).rounded()))%")
                        .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.92))
                        .fixedSize(horizontal: true, vertical: false)
                }

                Button {
                    opacity = min(0.75, (opacity + 0.10).rounded(toPlaces: 2))
                    if selectedExample == nil && exampleCount > 0 { selectedExample = 0 }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(opacity >= 0.74 ? 0.35 : 0.9))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Increase ghost opacity")
            }
            .padding(.horizontal, 4)
            .frame(height: 44)
            .background(
                Capsule()
                    .fill(Color.black.opacity(0.76))
                    .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
            )
            .opacity(selectedExample != nil ? 1 : 0.55)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let p = pow(10.0, Double(places))
        return (self * p).rounded() / p
    }
}

/// Horizontal film-darkroom rail of Composition Guide cards (replaces tool row while `panel == .guides`).
/// Shows an Off tile first, starred favorites next, and each card with a live miniature vector preview.
struct CompositionGuideStrip: View {
    let selected: CompositionGuide?
    let favourites: Set<String>
    let isProUnlocked: Bool
    let onSelect: (CompositionGuide?) -> Void
    let onClose: () -> Void

    private var orderedGuides: [CompositionGuide] {
        let favs = CompositionGuide.all.filter { favourites.contains($0.id) }
        let rest = CompositionGuide.all.filter { !favourites.contains($0.id) }
        return favs + rest
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    // Collapse / Done button
                    Button(action: onClose) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .frame(width: 44, height: 50)
                            .background(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Color.white.opacity(0.09))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("close guides strip")
                    .accessibilityLabel("Close guides")

                    // Off tile
                    Button { onSelect(nil) } label: {
                        VStack(spacing: 3) {
                            Image(systemName: "nosign")
                                .font(.system(size: 14, weight: .medium))
                            Text("Off")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(selected == nil ? Color.tungsten : .white.opacity(0.75))
                        .frame(width: 46, height: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(selected == nil ? Color.tungsten.opacity(0.16) : Color.white.opacity(0.07))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(selected == nil ? Color.tungsten : Color.white.opacity(0.14), lineWidth: selected == nil ? 1.2 : 0.8)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("guide-off")
                    .accessibilityLabel("No composition guide")

                    ForEach(orderedGuides) { guide in
                        let on = selected?.id == guide.id
                        let locked = !guide.isFree && !isProUnlocked
                        let fav = favourites.contains(guide.id)
                        Button { onSelect(on ? nil : guide) } label: {
                            ZStack(alignment: .bottom) {
                                if let ui = GuidePhotoCache.image(named: guide.thumbnailResource) {
                                    Image(uiImage: ui)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 58, height: 50)
                                        .clipped()
                                        .opacity(on ? 0.55 : 0.78)
                                } else {
                                    Color(white: 0.14)
                                }
                                CompositionPatternCanvas(pattern: guide.pattern, miniature: true)
                                    .frame(width: 58, height: 50)
                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.78)],
                                    startPoint: .center,
                                    endPoint: .bottom
                                )
                                Text(guide.shortName)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(on ? Color.tungsten : .white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 3)
                                    .padding(.bottom, 3)
                            }
                            .frame(width: 58, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(on ? Color.tungsten : Color.white.opacity(0.16), lineWidth: on ? 1.6 : 0.8)
                            )
                            .overlay(alignment: .topTrailing) {
                                if locked {
                                    Text("PRO")
                                        .font(.system(size: 7.5, weight: .heavy))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 4)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(Color.tungsten))
                                        .padding(3)
                                } else if fav {
                                    Image(systemName: "heart.fill")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .foregroundStyle(Color.tungsten)
                                        .shadow(color: .black.opacity(0.7), radius: 2)
                                        .padding(4)
                                }
                            }
                            .overlay {
                                if on {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundStyle(Color.tungsten)
                                        .shadow(color: .black.opacity(0.85), radius: 3)
                                        .offset(y: -5)
                                }
                            }
                        }
                        .id(guide.id)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("guide-\(guide.id)")
                        .accessibilityLabel(locked ? "\(guide.title), Pro" : guide.title)
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 14)
            }
            .onAppear {
                if let id = selected?.id { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

/// Full-craft `(i)` Composition Guide lesson sheet:
/// `COMPOSITION GUIDE` eyebrow, guide title, real editorial photo with exact vector overlay drawn on top,
/// and a crisp 2×2 hairline-divided 4-step shooting checklist (Camera Height, Focal, Distance, Placement).
struct CompositionGuideSheet: View {
    let guide: CompositionGuide
    let isFavourite: Bool
    let onToggleFavourite: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Int(guide.recommendedFocalMM))mm · \(guide.category)")
                            .font(.system(size: 13, weight: .medium)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.72))
                        Text(guide.title)
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.white)
                    }

                    // Example photograph with live vector overlay drawn right on top
                    Color.clear
                        .aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .overlay {
                            if let ui = GuidePhotoCache.image(named: guide.thumbnailResource) {
                                Image(uiImage: ui)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Color(white: 0.10)
                            }
                        }
                        .clipped()
                        .overlay {
                            CompositionPatternCanvas(pattern: guide.pattern, miniature: false)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.9)
                        )

                    // 2x2 hairline-divided 4-step shooting checklist
                    if guide.steps.count >= 4 {
                        VStack(spacing: 0) {
                            HStack(alignment: .top, spacing: 0) {
                                stepCell(guide.steps[0])
                                Rectangle().fill(Color.white.opacity(0.10)).frame(width: 0.8)
                                stepCell(guide.steps[1])
                            }
                            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.8)
                            HStack(alignment: .top, spacing: 0) {
                                stepCell(guide.steps[2])
                                Rectangle().fill(Color.white.opacity(0.10)).frame(width: 0.8)
                                stepCell(guide.steps[3])
                            }
                        }
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color(white: 0.08))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8)
                                )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color.black.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .accessibilityIdentifier("close guide info")
                    .accessibilityLabel("Close")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: onToggleFavourite) {
                        Image(systemName: isFavourite ? "heart.fill" : "heart")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(isFavourite ? Color.tungsten : .white.opacity(0.85))
                    }
                    .accessibilityLabel(isFavourite ? "Remove favourite guide" : "Favourite guide")
                }
            }
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .preferredColorScheme(.dark)
    }

    private func stepCell(_ step: CompositionGuide.Step) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Text("\(step.number)")
                    .font(.system(size: 11, weight: .bold)).monospacedDigit()
                    .foregroundStyle(.black)
                    .frame(width: 20, height: 20)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.tungsten))
                Text(step.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            Text(step.detail)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.68))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
