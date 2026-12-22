import SwiftUI

/// One photo of the album at a time, laid out and behaving as Dazz Cam's: the photo edge to edge across the screen, its
/// camera's name and year on a small tag at the top right, and at the foot Share, the heart and Delete. It opens at the
/// photo tapped, over the album's photos as shown; swipe between them, swipe down or Close to go back to the album.
/// Places are fractions of Dazz's frame (questions/pics/album/dazz-photo.png, 500 × 1080).
struct Roll: View {
    let studio: Studio
    @State private var files: [URL]
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var scale
    @GestureState private var drag = 0.0
    @State private var current: URL?
    @State private var asking = false
    @State private var comparing = false
    @State private var loadingLook = false
    @State private var reLook: LookStudio.Batch?

    init(studio: Studio, files: [URL], start: URL) {
        self.studio = studio
        _files = State(initialValue: files)
        _current = State(initialValue: start)
    }

    private var prints: [Print] {
        let kept = Dictionary(studio.prints.map { ($0.file, $0) }, uniquingKeysWith: { a, _ in a })
        return files.compactMap { kept[$0] }
    }

    var body: some View {
        GeometryReader { safe in
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                let hwSafe = Studio.hardwareSafeArea
                let topSafe = max(safe.safeAreaInsets.top, hwSafe.top)
                let bottomSafe = max(safe.safeAreaInsets.bottom, hwSafe.bottom)
                let px = Int(max(w, h) * scale)
                let shown = prints
                let p = shown.first { $0.id == current }
                ZStack {
                    Color.black
                    TabView(selection: $current) {
                        ForEach(shown) { p in
                            Whole(print: p, px: px, comparing: $comparing)
                                .frame(width: w, height: h * 0.66)
                                .position(x: w / 2, y: h * 0.48)
                                .accessibilityLabel(p.look.name)
                                .tag(Optional(p.id))
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .accessibilityIdentifier("roll")
                    .offset(y: max(0, drag))
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 18)
                            .updating($drag) { v, state, _ in
                                if v.translation.height > 0, abs(v.translation.height) > abs(v.translation.width) * 1.2 {
                                    state = v.translation.height
                                }
                            }
                            .onEnded { v in
                                if v.translation.height > 120, abs(v.translation.height) > abs(v.translation.width) * 1.2 {
                                    dismiss()
                                }
                            }
                    )
                    top(w, h, topSafe: topSafe, p)
                    foot(w, h, bottomSafe: bottomSafe, p)
                }
            }
            .ignoresSafeArea()
        }
        .statusBarHidden()
        .sensoryFeedback(.impact(weight: .light), trigger: comparing)
        .onChange(of: current) { _, _ in comparing = false }
        .fullScreenCover(item: $reLook) { batch in
            LookStudio(studio: studio, sources: batch.sources, initial: batch.initial) {
                if let newest = studio.prints.first, !files.contains(newest.file) {
                    files.insert(newest.file, at: 0)
                    current = newest.file
                }
            }
        }
        .asksToDelete(1, isPresented: $asking) {
            let all = prints
            guard let i = all.firstIndex(where: { $0.id == current }) else { return }
            let left = all.filter { $0.id != current }
            studio.delete([all[i].file])
            if left.isEmpty { dismiss() } else { current = left[min(i, left.count - 1)].id }
        }
    }

    private func top(_ w: Double, _ h: Double, topSafe: Double, _ p: Print?) -> some View {
        let t = h * 31 / 1080, y = max(topSafe + 24, h * 47 / 1080), inset = w * 31 / 500
        return ZStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: t * 0.42, weight: .bold)).foregroundStyle(.white)
                    .frame(width: t, height: t)
                    .background(Circle().fill(.black).stroke(Color(white: 0.22), lineWidth: 1))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
            .accessibilityIdentifier("close roll")
            .position(x: inset + t / 2, y: y)
            if comparing {
                Text("Original")
                    .font(.system(size: t * 0.44, weight: .bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, t * 0.48)
                    .frame(height: t)
                    .background(Capsule().fill(Color.tungsten))
                    .fixedSize()
                    .accessibilityIdentifier("roll original badge")
                    .position(x: w / 2, y: h * 88 / 1080)
            }
            if files.count > 1, let cur = current, let idx = files.firstIndex(of: cur) {
                Text("\(idx + 1) / \(files.count)")
                    .font(.system(size: t * 0.44, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.75))
                    .position(x: w / 2, y: y)
            }
            if let p {
                Text(p.look.name)
                    .font(.system(size: t * 0.44, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, t * 0.42)
                    .frame(height: t)
                    .background(Capsule().fill(.black).stroke(Color(white: 0.22), lineWidth: 1))
                    .fixedSize()
                    .accessibilityIdentifier("camera tag")
                    .frame(width: w - 2 * inset, alignment: .trailing)
                    .position(x: w / 2, y: y)
            }
        }
    }

    private func foot(_ w: Double, _ h: Double, bottomSafe: Double, _ p: Print?) -> some View {
        let d = w * 62 / 500, y = min(h * 1005.5 / 1080, h - max(bottomSafe, 8) - d / 2 - 8), x0 = w * 71.5 / 500, span = w - 2 * x0
        return ZStack {
            if let p {
                ShareLink(item: p.file) { roundButton("square.and.arrow.up", d, glyph: 0.42) }
                    .accessibilityLabel("Share")
                    .position(x: x0, y: y)
                Button {
                    guard !loadingLook else { return }
                    loadingLook = true
                    let file = p.file, look = p.look
                    Task {
                        defer { loadingLook = false }
                        if let data = await Task.detached(priority: .userInitiated, operation: { Studio.originalData(at: file) }).value {
                            reLook = LookStudio.Batch(sources: [data], initial: look)
                        } else {
                            studio.failure = "That photo can't be opened."
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "camera.filters")
                            .font(.system(size: d * 0.36, weight: .semibold))
                        Text("Looks")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: max(d, 44))
                    .background(Capsule().fill(Color.tungsten.opacity(0.24)).strokeBorder(Color.tungsten.opacity(0.65), lineWidth: 1))
                }
                    .disabled(loadingLook)
                    .accessibilityLabel("Try looks")
                    .accessibilityIdentifier("try looks")
                    .position(x: x0 + span / 3, y: y)
                Button { studio.favour(p.file, !p.favourite) } label: { roundButton(p.favourite ? "heart.fill" : "heart", d, glyph: 0.42) }
                    .accessibilityLabel("Favourite")
                    .accessibilityAddTraits(p.favourite ? .isSelected : [])
                    .sensoryFeedback(.selection, trigger: p.favourite)
                    .position(x: x0 + span * 2 / 3, y: y)
                Button { asking = true } label: { roundButton("trash", d, glyph: 0.42) }
                    .accessibilityLabel("Delete")
                    .position(x: w - x0, y: y)
            }
        }
    }
}

private struct Whole: View {
    let print: Print
    let px: Int
    @Binding var comparing: Bool
    @State private var image: UIImage?
    @State private var original: UIImage?

    init(print: Print, px: Int, comparing: Binding<Bool>) {
        self.print = print
        self.px = px
        _comparing = comparing
        _image = State(initialValue: Thumbs.cached(print.file))
    }

    var body: some View {
        ZStack {
            if let shown = comparing ? (original ?? image) : image {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFit()
            }
        }
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.15, maximumDistance: 24, pressing: { down in
            if original != nil { comparing = down } else if !down { comparing = false }
        }, perform: {})
        .task(id: print.file) {
            async let w = Thumbs.whole(print.file, within: px)
            async let o = Thumbs.original(print.file, within: px)
            if let whole = await w { image = whole }
            original = await o
        }
    }
}
