import ImageIO
import MoneyKit
import SwiftUI

/// The album, laid out and behaving as Dazz Cam's: every film version the app developed, kept in its own storage across
/// launches until deleted here, three across, newest first. The pill at the top shows all photos, the favourites or one
/// camera's; the checked box starts selecting, to share or delete; the camera at the foot, or a pull down, goes back to
/// the camera; a tap on a photo opens it alone. Its grid is made from small thumbnails, never the full film versions.
struct Album: View {
    let studio: Studio
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var scale
    @State private var filter = Filter.all
    @State private var selecting = false
    @State private var checked: Set<URL> = []
    @State private var open: Print?
    @State private var asking = false
    @State private var reviewBannerDismissed = false

    private var isAutomatedLaunch: Bool {
        let a = ProcessInfo.processInfo.arguments
        return a.contains("-skipOnboarding") || a.contains("-resetOnboarding") || a.contains("-scene") || a.contains("-timing")
    }

    private static let gap = 1.5

    enum Filter: Hashable {
        case all, favourites, camera(Look)

        var name: String {
            switch self {
            case .all: "All Photos"
            case .favourites: "Favourites"
            case .camera(let look): look.name
            }
        }
    }

    private var shown: [Print] {
        studio.prints.filter { p in
            switch filter {
            case .all: true
            case .favourites: p.favourite
            case .camera(let look): p.look == look
            }
        }
    }

    private var filters: [Filter] {
        [.all] + (studio.prints.contains(where: \.favourite) ? [.favourites] : [])
            + Look.shelf.filter { look in studio.prints.contains { $0.look == look } }.map(Filter.camera)
    }

    var body: some View {
        GeometryReader { safe in
            GeometryReader { g in
                let h = g.size.height, w = g.size.width
                let hwSafe = Studio.hardwareSafeArea
                let topSafe = max(safe.safeAreaInsets.top, hwSafe.top)
                let bottomSafe = max(safe.safeAreaInsets.bottom, hwSafe.bottom)
                let side = (w - 2 * Album.gap) / 3
                ZStack(alignment: .top) {
                    Color.black
                    if shown.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "camera")
                                .font(.system(size: 36, weight: .light))
                                .foregroundStyle(.white.opacity(0.42))
                            Text("No photos yet")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.88))
                            Text("Take a shot to start your roll.")
                                .font(.system(size: 14, weight: .regular))
                                .foregroundStyle(.white.opacity(0.55))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("album empty")
                    } else {
                        ScrollView {
                            VStack(spacing: 12) {
                                if !selecting, !reviewBannerDismissed, !isAutomatedLaunch,
                                   HalviTelemetry.review.shouldShowInlineBanner {
                                    ReviewNudgeCard(
                                        appName: "Halvi",
                                        appStoreID: "6836585219",
                                        accent: Color(red: 1.0, green: 0.62, blue: 0.22),
                                        onRate: {
                                            HalviTelemetry.review.markPrompted()
                                            withAnimation(.snappy) { reviewBannerDismissed = true }
                                        },
                                        onDismiss: {
                                            HalviTelemetry.review.dismissInlineBanner()
                                            withAnimation(.snappy) { reviewBannerDismissed = true }
                                        }
                                    )
                                    .padding(.horizontal, 14)
                                }
                                LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: Album.gap), count: 3), spacing: Album.gap) {
                                    ForEach(shown) { p in cell(p, side) }
                                }
                            }
                            .padding(.top, max(topSafe + 56, h * 155 / 1080))
                            .padding(.bottom, max(bottomSafe + 100, h * 160 / 1080))
                        }
                        .scrollBounceBehavior(.always)
                        .ignoresSafeArea()
                        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top < -80 } action: { _, pulled in
                            if pulled, !selecting { dismiss() }
                        }
                        .accessibilityIdentifier("album")
                    }
                    top(w)
                        .frame(width: w, height: w * 56 / 500)
                        .position(x: w / 2, y: max(topSafe + 28, h * 101 / 1080))
                    foot(w)
                        .frame(width: w, height: w * 82 / 500)
                        .position(x: w / 2, y: min(h * 977 / 1080, h - max(bottomSafe, 8) - 44))
                }
            }
            .ignoresSafeArea()
        }
        .statusBarHidden()
        .onChange(of: filters) { _, now in if !now.contains(filter) { filter = .all } }
        .fullScreenCover(item: $open) { p in Roll(studio: studio, files: shown.map(\.file), start: p.file) }
        .asksToDelete(checked.count, isPresented: $asking) {
            studio.delete(checked)
            checked = []
            selecting = false
        }
    }

    private func cell(_ p: Print, _ side: Double) -> some View {
        let on = checked.contains(p.file)
        return Button {
            if !selecting { open = p } else if on { checked.remove(p.file) } else { checked.insert(p.file) }
        } label: {
            Color.clear
                .frame(width: side, height: side)
                .overlay { Thumb(print: p, px: Int(side * scale)) }
                .clipped()
                .overlay { if on { Color.black.opacity(0.3) } }
                .overlay(alignment: .bottomTrailing) {
                    if selecting {
                        ZStack {
                            Circle().fill(on ? Color.white : Color.black.opacity(0.25))
                            Circle().stroke(.white, lineWidth: 1.5)
                            if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .heavy)).foregroundStyle(.black) }
                        }
                        .frame(width: 22, height: 22)
                        .padding(7)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.look.name)
        .accessibilityIdentifier("album photo")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func top(_ w: Double) -> some View {
        let d = max(w * 56 / 500, 44)
        return ZStack {
            if selecting {
                Text("\(checked.count) Selected")
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: d)
                    .background(Capsule().fill(Color(white: 0.13)))
                    .accessibilityIdentifier("checked")
            } else {
                Menu {
                    Picker("Photos", selection: $filter) {
                        ForEach(filters, id: \.self) { Text($0.name).tag($0) }
                    }
                } label: {
                    HStack(spacing: 0) {
                        Text(filter.name).font(.system(size: 16, weight: .medium))
                        Spacer(minLength: 14)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.leading, 18).padding(.trailing, 20)
                    .frame(height: d)
                    .frame(minWidth: w * 178 / 500)
                    .fixedSize()
                    .background(Capsule().fill(Color(white: 0.11)))
                }
                .accessibilityIdentifier("album filter")
            }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) {
            if selecting {
                Button {
                    selecting = false
                    checked = []
                } label: {
                    Text("Cancel")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: d)
                        .background(Capsule().fill(Color(white: 0.13)))
                }
                .accessibilityLabel("Close")
                .accessibilityIdentifier("end selecting")
                .padding(.leading, 16)
            }
        }
        .overlay(alignment: .trailing) {
            if selecting {
                let allSelected = !shown.isEmpty && checked.count == shown.count
                Button {
                    if allSelected {
                        checked = []
                    } else {
                        checked = Set(shown.map(\.file))
                    }
                } label: {
                    Text(allSelected ? "Clear" : "Select All")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: d)
                        .background(Capsule().fill(Color(white: 0.13)))
                }
                .padding(.trailing, 16)
            } else if !shown.isEmpty {
                Button { selecting = true } label: {
                    Image(systemName: "checkmark.square").font(.system(size: 19, weight: .regular)).foregroundStyle(.white)
                        .frame(width: d, height: d)
                        .background(Circle().fill(Color(white: 0.11)))
                }
                .accessibilityLabel("Select")
                .padding(.trailing, 16)
            }
        }
    }

    private func foot(_ w: Double) -> some View {
        let d = w * 82 / 500, x = w * 80 / 500
        return ZStack {
            if selecting {
                ShareLink(items: shown.map(\.file).filter { checked.contains($0) }) { roundButton("square.and.arrow.up", d) }
                    .accessibilityLabel("Share")
                    .disabled(checked.isEmpty)
                    .opacity(checked.isEmpty ? 0.4 : 1)
                    .position(x: x, y: d / 2)
                Button { asking = true } label: {
                    Image(systemName: "trash").font(.system(size: d * 0.28, weight: .medium))
                        .foregroundStyle(checked.isEmpty ? .white : Color(red: 1, green: 0.36, blue: 0.34))
                        .frame(width: d, height: d)
                        .background(Circle().fill(checked.isEmpty ? Color(white: 0.11) : Color(red: 0.24, green: 0.08, blue: 0.08)))
                }
                    .accessibilityLabel("Delete")
                    .disabled(checked.isEmpty)
                    .opacity(checked.isEmpty ? 0.4 : 1)
                    .position(x: w - x, y: d / 2)
            } else {
                Button { dismiss() } label: {
                    Image(systemName: "camera.fill").font(.system(size: d * 0.3, weight: .medium)).foregroundStyle(.black)
                        .frame(width: d, height: d)
                        .background(Circle().fill(Color(white: 0.85)))
                }
                .accessibilityLabel("Camera")
                .accessibilityIdentifier("album camera")
                .position(x: x, y: d / 2)
            }
        }
    }

}

func roundButton(_ symbol: String, _ d: Double, glyph: Double = 0.28) -> some View {
    Image(systemName: symbol).font(.system(size: d * glyph, weight: .medium)).foregroundStyle(.white)
        .frame(width: d, height: d)
        .background(Circle().fill(Color(white: 0.11)))
}

extension View {
    func asksToDelete(_ n: Int, isPresented: Binding<Bool>, delete: @escaping () -> Void) -> some View {
        alert(n == 1 ? "Delete this photo from the album?" : "Delete \(n) photos from the album?", isPresented: isPresented) {
            Button("Delete", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) {}
        } message: {
            if Library.on && Library.isAuthorized {
                Text(n == 1 ? "Removes this photo from Halvi. Your copy in Apple Photos stays untouched." : "Removes these photos from Halvi. Your copies in Apple Photos stay untouched.")
            } else if Library.on {
                Text(n == 1 ? "This photo isn't in your photo library and will be permanently removed." : "These photos aren't in your photo library and will be permanently removed.")
            } else {
                Text(n == 1 ? "Removes this photo from Halvi's album." : "Removes these photos from Halvi's album.")
            }
        }
    }
}

struct Thumb: View {
    let print: Print
    let px: Int
    @State private var image: UIImage?

    init(print: Print, px: Int) {
        self.print = print
        self.px = px
        _image = State(initialValue: Thumbs.cached(print.file, covering: px))
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .task(id: print.file) {
            if let small = await Thumbs.small(print.file, covering: px) { image = small }
        }
    }
}

nonisolated enum Thumbs {
    nonisolated(unsafe) private static let cache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.totalCostLimit = 96 << 20
        return c
    }()

    static func cached(_ file: URL, covering px: Int = 0) -> UIImage? {
        guard let image = cache.object(forKey: file as NSURL), let cg = image.cgImage, min(cg.width, cg.height) >= px - 2 else { return nil }
        return image
    }

    static func small(_ file: URL, covering px: Int) async -> UIImage? {
        if let hit = cached(file, covering: px) { return hit }
        guard let image = await Task.detached(priority: .userInitiated, operation: { make(file, px, covering: true) }).value,
              let cg = image.cgImage else { return nil }
        cache.setObject(image, forKey: file as NSURL, cost: cg.bytesPerRow * cg.height)
        return image
    }

    static func whole(_ file: URL, within px: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated, operation: { make(file, px, covering: false) }).value
    }

    static func original(_ file: URL, within px: Int) async -> UIImage? {
        await Task.detached(priority: .userInitiated, operation: { make(file, px, covering: false, index: 1) }).value
    }

    private static func make(_ file: URL, _ px: Int, covering: Bool, index: Int = 0) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(src) > index,
              let p = CGImageSourceCopyPropertiesAtIndex(src, index, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0 else { return nil }
        if index > 0 {
            let m0 = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any]
            let tiff = m0?[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
            guard tiff?[kCGImagePropertyTIFFSoftware as String] as? String == Darkroom.keeps else { return nil }
        }
        let long = max(w, h), short = min(w, h)
        let side = covering ? Int((Double(px) * Double(long) / Double(short)).rounded(.up)) : px
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: min(side, long),
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, index, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}
