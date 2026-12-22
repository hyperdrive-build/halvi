import CoreImage
import ImageIO
import SwiftUI

/// Live film audition for imported photos and album re-looks: swipe or tap through every look in real time on your
/// photo, press and hold to compare against the clean original, sweep a split divider between original and film,
/// tune exposure, warmth and film character, toggle date stamp or film flaws, and save full-res.
struct LookStudio: View {
    struct Batch: Identifiable {
        let id = UUID()
        let sources: [Data]
        let initial: Look
    }

    let studio: Studio
    let sources: [Data]
    let onSaved: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var selected: Look
    @State private var stamp: Bool
    @State private var effects: Bool
    @State private var index = 0
    @State private var proxy: CIImage?
    @State private var originalImage: UIImage?
    @State private var previewImage: UIImage?
    @State private var comparing = false
    @State private var split = false
    @State private var splitAt = 0.5
    @State private var tuning = false
    @State private var exposure = 0.0
    @State private var warmth = 0.0
    @State private var character = 1.0
    @State private var saving = false
    @State private var loadFailed = false
    @State private var paywallLook: Look?
    @State private var seed = UInt64.random(in: 0...UInt64.max)
    @State private var taken = Date()

    init(studio: Studio, sources: [Data], initial: Look, onSaved: (() -> Void)? = nil) {
        self.studio = studio
        self.sources = sources
        self.onSaved = onSaved
        _selected = State(initialValue: initial)
        _stamp = State(initialValue: studio.stamp)
        _effects = State(initialValue: studio.effects)
    }

    private var currentData: Data? {
        guard !sources.isEmpty else { return nil }
        return sources[min(index, sources.count - 1)]
    }

    private var renderKey: String {
        "\(index)-\(selected.id)-\(stamp)-\(effects)-\(seed)-\(exposure)-\(warmth)-\(character)"
    }

    var body: some View {
        GeometryReader { safe in
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                let hwSafe = Studio.hardwareSafeArea
                let topInset = max(safe.safeAreaInsets.top, hwSafe.top, h < 700 ? 12 : 59)
                let bottomInset = max(safe.safeAreaInsets.bottom, hwSafe.bottom, h < 700 ? 12 : 34)
                ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 0) {
                    topBar(w)
                        .padding(.top, topInset + 4)
                        .padding(.horizontal, 16)

                    Spacer(minLength: 4)

                    stage(w: w, maxH: h * (tuning ? 0.54 : 0.66))

                    if sources.count > 1 {
                        Text("\(index + 1) / \(sources.count)")
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.65))
                            .padding(.top, 8)
                            .accessibilityIdentifier("studio count")
                    }

                    Spacer(minLength: 4)

                    quickToggles
                        .padding(.bottom, 6)

                    if tuning {
                        tuneBar
                            .padding(.horizontal, 20)
                            .padding(.bottom, bottomInset + 10)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        CameraStrip(selected: $selected, favourites: studio.favouriteLooks, idPrefix: "studio-camera-")
                            .frame(width: w, height: 58)
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0),
                                        .init(color: .black, location: 0.06),
                                        .init(color: .black, location: 0.94),
                                        .init(color: .clear, location: 1),
                                    ],
                                    startPoint: .leading, endPoint: .trailing
                                )
                            )
                            .padding(.bottom, bottomInset + 10)
                            .transition(.opacity)
                    }
                }
                if saving {
                    ZStack {
                        Color.black.opacity(0.68).ignoresSafeArea()
                        HStack(spacing: 12) {
                            ProgressView().tint(.white)
                            Text("Saving…")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 14)
                        .background(Capsule().fill(Color(white: 0.14)).stroke(Color.white.opacity(0.16), lineWidth: 1))
                    }
                    .accessibilityElement()
                    .accessibilityIdentifier("studio saving")
                }
                }
            }
            .ignoresSafeArea()
        }
        .statusBarHidden()
        .presentationBackground(.black)
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(.impact(weight: .light), trigger: comparing)
        .task(id: index) { await loadProxy() }
        .task(id: renderKey) { await renderPreview() }
        .alert("Photos access is off", isPresented: Binding(
            get: { studio.photosDenied },
            set: { if !$0 { studio.photosDenied = false; onSaved?(); dismiss() } }
        )) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Open the last photo in Halvi to share it. Allow access in Settings to save future photos to Photos.")
        }
        .alert(studio.failure ?? "", isPresented: Binding(
            get: { studio.failure != nil },
            set: { if !$0 { studio.failure = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
        .sheet(item: $paywallLook) { look in
            Onboarding(paywallLook: look) { _, _ in
                paywallLook = nil
            }
            .ignoresSafeArea()
        }
    }

    private func topBar(_ w: Double) -> some View {
        HStack(spacing: 8) {
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color(white: 0.10)).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .disabled(saving)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("close look studio")

            Spacer(minLength: 4)

            Group {
                if comparing {
                    Text("Original")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(Color.tungsten))
                        .accessibilityIdentifier("original badge")
                } else {
                    StockTag(look: selected, size: 13)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 12)
                        .frame(height: 30)
                        .background(Capsule().fill(Color(white: 0.10)).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                        .accessibilityIdentifier("studio look pill")
                }
            }
            .animation(.easeOut(duration: 0.15), value: comparing)

            Spacer(minLength: 4)

            Button {
                guard !saving else { return }
                let requiresProSave = (!selected.isFree || sources.count > 1) && !HalviTelemetry.isProUnlocked
                if requiresProSave {
                    paywallLook = selected
                    return
                }
                saving = true
                Task {
                    await studio.develop(sources: sources, as: selected, stamp: stamp, effects: effects,
                                         exposureBias: exposure, warmthShift: warmth, characterScale: character)
                    saving = false
                    if !studio.photosDenied && studio.failure == nil {
                        onSaved?()
                        dismiss()
                    }
                }
            } label: {
                let requiresProSave = (!selected.isFree || sources.count > 1) && !HalviTelemetry.isProUnlocked
                let saveTitle = sources.count > 1 ? String(localized: "Save \(sources.count)") : String(localized: "Save")
                Text(requiresProSave ? String(localized: "Unlock Pro") : saveTitle)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 16)
                    .frame(height: 36)
                    .background(Capsule().fill(.white))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .disabled(saving || sources.isEmpty || loadFailed || proxy == nil)
            .accessibilityLabel(((!selected.isFree || sources.count > 1) && !HalviTelemetry.isProUnlocked) ? String(localized: "Unlock Pro") : (sources.count > 1 ? String(localized: "Save \(sources.count)") : String(localized: "Save")))
            .accessibilityIdentifier("save look")
        }
        .frame(height: 44)
    }

    private func stage(w: Double, maxH: Double) -> some View {
        ZStack {
            if split, let film = previewImage, let original = originalImage {
                splitCompare(film: film, original: original, w: w, maxH: maxH)
            } else if let shown = comparing ? (originalImage ?? previewImage) : (previewImage ?? originalImage) {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFit()
                    .overlay(stageRim)
                    .frame(maxWidth: w, maxHeight: maxH)
                    .accessibilityIdentifier("studio preview")
            } else if loadFailed {
                VStack(spacing: 10) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.white.opacity(0.5))
                    Text("Couldn't open this photo")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.88))
                    Text("Try another photo from your library.")
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .frame(width: w, height: maxH * 0.6)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("studio load failed")
            } else {
                ProgressView().tint(.white)
                    .frame(width: w, height: maxH * 0.6)
            }
        }
        .frame(width: w, height: maxH)
        .contentShape(Rectangle())
        .onLongPressGesture(minimumDuration: 0.15, maximumDistance: 24, pressing: { down in
            comparing = down && !split
        }, perform: {})
        .simultaneousGesture(
            DragGesture(minimumDistance: 36).onEnded { v in
                guard !comparing, !split, abs(v.translation.width) > abs(v.translation.height) else { return }
                let step = v.translation.width < 0 ? 1 : -1
                if sources.count > 1 {
                    index = min(max(index + step, 0), sources.count - 1)
                } else if let i = Look.shelf.firstIndex(of: selected) {
                    selected = Look.shelf[min(max(i + step, 0), Look.shelf.count - 1)]
                }
            }
        )
    }

    /// Original on the left, film on the right, in one aspect-fitted frame. The film is a centred crop of the
    /// original, so filling the original into the film's frame lines every pixel up across the divider.
    private func splitCompare(film: UIImage, original: UIImage, w: Double, maxH: Double) -> some View {
        let k = min(w / film.size.width, maxH / film.size.height)
        let fw = film.size.width * k, fh = film.size.height * k
        let x = fw * splitAt
        return ZStack(alignment: .topLeading) {
            Image(uiImage: film).resizable().frame(width: fw, height: fh)
            Image(uiImage: original).resizable().scaledToFill().frame(width: fw, height: fh).clipped()
                .mask(alignment: .leading) { Rectangle().frame(width: x) }
            HStack {
                splitTag(String(localized: "Original"))
                Spacer(minLength: 8)
                splitTag(selected.name)
            }
            .padding(10)
            Rectangle().fill(Color.tungsten).frame(width: 1, height: fh).offset(x: x - 0.5)
            Capsule().fill(Color.tungsten)
                .frame(width: 6, height: 36)
                .shadow(color: .black.opacity(0.4), radius: 3)
                .offset(x: x - 3, y: fh / 2 - 18)
        }
        .frame(width: fw, height: fh)
        .overlay(stageRim)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            splitAt = min(max(v.location.x / fw, 0), 1)
        })
        .accessibilityElement()
        .accessibilityLabel("Split compare")
        .accessibilityValue("\(Int(splitAt * 100))% original")
        .accessibilityIdentifier("studio preview")
    }

    private var stageRim: some View {
        Rectangle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75).allowsHitTesting(false)
    }

    private func splitTag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Capsule().fill(.black.opacity(0.5)))
    }

    private var tuneBar: some View {
        let coolLabel = String(localized: "Cool")
        let warmLabel = String(localized: "Warm")
        return VStack(spacing: 2) {
            dial("Exposure", value: $exposure, in: -1...1, rest: 0,
                 readout: abs(exposure) < 0.01 ? "0 EV" : String(format: "%+.1f EV", exposure))
            dial("Warmth", value: $warmth, in: -1...1, rest: 0,
                 readout: abs(warmth) < 0.01 ? String(localized: "Neutral") : "\(warmth < 0 ? coolLabel : warmLabel) \(Int((abs(warmth) * 100).rounded()))")
            dial("Film", value: $character, in: 0...1.0, rest: 1,
                 readout: "\(Int((character * 100).rounded()))%")
        }
    }

    private func dial(_ label: LocalizedStringKey, value: Binding<Double>, in range: ClosedRange<Double>, rest: Double, readout: String) -> some View {
        let resting = abs(value.wrappedValue - rest) < 0.01
        return HStack(spacing: 10) {
            Button { value.wrappedValue = rest } label: {
                Text(label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 68, height: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Resets control")
            TuneTrackSlider(value: value, range: range, rest: rest)
                .accessibilityLabel(label)
                .accessibilityValue(readout)
            Text(readout)
                .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                .foregroundStyle(resting ? Color.white.opacity(0.65) : Color.tungsten)
                .frame(width: 64, alignment: .trailing)
        }
        .frame(height: 44)
        .sensoryFeedback(.selection, trigger: resting)
    }

    private var quickToggles: some View {
        VStack(spacing: 4) {
            HStack(spacing: 2) {
                deckSegment("Stocks", active: !tuning) {
                    withAnimation(.easeOut(duration: 0.2)) { tuning = false }
                }
                .accessibilityIdentifier("stocks tab")
                deckSegment("Tune", active: tuning) {
                    if HalviTelemetry.isProUnlocked {
                        withAnimation(.easeOut(duration: 0.2)) { tuning = true }
                    } else {
                        paywallLook = selected
                    }
                }
                .accessibilityIdentifier("tune toggle")
            }
            .padding(2)
            .background(Capsule().fill(Color(white: 0.10)).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))

            HStack(spacing: 8) {
                togglePill("Split", on: split) {
                    split.toggle()
                    splitAt = 0.5
                }
                .accessibilityIdentifier("split compare toggle")
                if selected.stamp != nil {
                    togglePill("Date", on: stamp) { stamp.toggle() }
                        .accessibilityIdentifier("studio date toggle")
                }
                if selected.hasEffects {
                    togglePill("Flaws", on: effects) { effects.toggle() }
                        .accessibilityIdentifier("studio flaws toggle")
                }
            }
        }
        .padding(.horizontal, 12)
    }

    private func deckSegment(_ label: LocalizedStringKey, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(active ? Color.black : Color.white.opacity(0.75))
                .padding(.horizontal, 11)
                .frame(height: 28)
                .background(Capsule().fill(active ? Color.white : Color.clear))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    /// A darkroom toggle: its lamp glows tungsten while it is on.
    private func togglePill(_ label: LocalizedStringKey, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().fill(on ? Color.tungsten : Color.white.opacity(0.2)).frame(width: 6, height: 6)
                    .shadow(color: Color.tungsten.opacity(on ? 0.6 : 0), radius: 3)
                Text(label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white.opacity(on ? 1 : 0.7))
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(Capsule().fill(Color(white: 0.10)).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(on ? "on" : "off")
    }

    private func loadProxy() async {
        loadFailed = false
        guard let data = currentData else { loadFailed = true; return }
        let useToday = studio.stampToday
        let loaded = await Task.detached(priority: .userInitiated) { () -> (SendableImage, UIImage, Date)? in
            guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 1400,
            ]
            guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else { return nil }
            let ci = CIImage(cgImage: cg)
            let date: Date
            if useToday {
                date = Date()
            } else {
                let full = CIImage(data: data, options: [.applyOrientationProperty: true])
                date = full.flatMap(Studio.taken) ?? Date()
            }
            return (SendableImage(image: ci), UIImage(cgImage: cg), date)
        }.value
        guard !Task.isCancelled else { return }
        guard let loaded else {
            proxy = nil
            originalImage = nil
            previewImage = nil
            loadFailed = true
            return
        }
        proxy = loaded.0.image
        originalImage = loaded.1
        taken = loaded.2
        await renderPreview()
    }

    private func renderPreview() async {
        guard let proxy else { return }
        let input = SendableImage(image: proxy)
        let look = selected
        let shot = Shot(seed: seed, date: taken, stamp: stamp && look.stamp != nil, preview: false, effects: effects, grain: 1.0,
                        exposureBias: exposure, warmthShift: warmth, characterScale: character)
        let rendered = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let dr = Darkroom.shared
            let img = dr.develop(input.image, look, shot)
            guard let cg = dr.cgImage(img) else { return nil }
            return UIImage(cgImage: cg)
        }.value
        guard !Task.isCancelled, let rendered else { return }
        previewImage = rendered
    }
}

/// A darkroom tuning track: the tungsten fill runs from zero to the thumb (from the centre on a bipolar range, so zero
/// shows no fill), with a tick at the resting value. Drag or tap anywhere on the track to set it.
private struct TuneTrackSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let rest: Double

    private static let step = 0.05
    private static let thumb = 22.0

    private func set(_ v: Double) {
        value = min(max((v / Self.step).rounded() * Self.step, range.lowerBound), range.upperBound)
    }

    var body: some View {
        GeometryReader { g in
            let track = g.size.width - Self.thumb
            let span = range.upperBound - range.lowerBound
            let x = { (v: Double) in Self.thumb / 2 + (v - range.lowerBound) / span * track }
            let zero = x(min(max(0, range.lowerBound), range.upperBound))
            let at = x(value)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.16)).frame(height: 4)
                    .padding(.horizontal, Self.thumb / 2)
                Capsule().fill(Color.tungsten)
                    .frame(width: abs(at - zero), height: 4)
                    .offset(x: min(at, zero))
                Capsule().fill(Color.white.opacity(0.55))
                    .frame(width: 1.5, height: 12)
                    .offset(x: x(rest) - 0.75)
                Circle().fill(.white)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .frame(width: Self.thumb, height: Self.thumb)
                    .offset(x: at - Self.thumb / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                set(range.lowerBound + (v.location.x - Self.thumb / 2) / track * span)
            })
        }
        .accessibilityElement()
        .accessibilityAdjustableAction { d in set(value + (d == .increment ? Self.step : -Self.step)) }
    }
}
