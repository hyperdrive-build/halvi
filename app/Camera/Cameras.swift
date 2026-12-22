import MoneyKit
import SwiftUI

/// The camera in use's samples and every camera on cards, each over the whole screen, opened from the strip of cameras
/// on the camera screen; laid out as Dazz Cam's samples and list. Places are fractions of Dazz's frames
/// (questions/pics/samples, 500 × 1080).
struct Cameras: View {
    enum Page: String, Identifiable { case samples, list; var id: String { rawValue } }

    let page: Page
    @Binding var selected: Look
    var favourites: Set<String> = []
    var isPro: Bool = true
    var onSelectLocked: ((Look) -> Void)? = nil
    var onToggleFavourite: ((String) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var drag = 0.0
    @State private var film: String?

    static let groups = [("35MM FILM", "35mm"), ("120 FILM", "120"), ("INSTANT", "Instant"), ("DIGITAL", "Digital")].map { film, short in
        (film: film, short: short, looks: Look.shelf.filter { $0.kind.film == film })
    }
    static let grey = Color(white: 0.11)

    var body: some View {
        GeometryReader { safe in
            GeometryReader { g in
                let h = g.size.height, w = g.size.width
                let hwSafe = Studio.hardwareSafeArea
                let topSafe = max(safe.safeAreaInsets.top, hwSafe.top)
                let bottomSafe = max(safe.safeAreaInsets.bottom, hwSafe.bottom)
                ZStack(alignment: .top) {
                    Color.black
                    switch page {
                    case .samples:
                        sampled(w, h, topSafe: topSafe, bottomSafe: bottomSafe)
                    case .list:
                        VStack(spacing: 0) {
                            VStack(spacing: 2) {
                                HStack {
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text("Film").font(.system(size: 22, weight: .semibold))
                                        Text("Cameras").font(.system(size: 24, weight: .medium, design: .serif).italic())
                                    }
                                    .foregroundStyle(.white)
                                    .accessibilityElement(children: .combine)
                                    .accessibilityAddTraits(.isHeader)
                                    Spacer()
                                    round("xmark", "Close list", 36) { dismiss() }
                                }
                                HStack(spacing: 6) {
                                    filter("All", nil)
                                    ForEach(Cameras.groups, id: \.film) { filter($0.short, $0.film) }
                                    Spacer(minLength: 0)
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.top, max(topSafe + 10, 22))
                            .padding(.bottom, 6)
                            .background(Color.black.opacity(0.95))
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
                            }
                            cards(w, h)
                        }
                    }
                }
                .offset(y: max(0, drag))
                .gesture(
                    DragGesture(minimumDistance: 20)
                        .onChanged { v in if abs(v.translation.height) > abs(v.translation.width) { drag = v.translation.height } }
                        .onEnded { v in
                            if drag > 120 || v.predictedEndTranslation.height > 260 { dismiss() } else { withAnimation(.snappy) { drag = 0 } }
                        },
                    isEnabled: page == .list
                )
            }
            .ignoresSafeArea()
        }
        .duoCreaseSafe(padding: 12)
        .ignoresSafeArea()
        .statusBarHidden()
        .presentationBackground(.black)
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(.selection, trigger: film)
    }

    private func filter(_ label: String, _ value: String?) -> some View {
        let on = film == value
        return Button {
            withAnimation(.snappy(duration: 0.25)) { film = value }
        } label: {
            Text(label)
                .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                .foregroundStyle(on ? Color.black : Color.white.opacity(0.78))
                .padding(.horizontal, 13)
                .frame(height: 32)
                .background(Capsule().fill(on ? Color.tungsten : Cameras.grey).strokeBorder(Color.white.opacity(on ? 0 : 0.14), lineWidth: 0.75))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func round(_ symbol: String, _ label: String, _ d: Double, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: d * 0.42, weight: .semibold)).foregroundStyle(.white)
                .frame(width: d, height: d)
                .background(Circle().fill(Cameras.grey).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                .frame(width: max(d, 44), height: max(d, 44))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private func sampled(_ w: Double, _ h: Double, topSafe: Double, bottomSafe: Double) -> some View {
        ZStack(alignment: .bottom) {
            Color.black
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: h * 8 / 1080) {
                    ForEach(1...3, id: \.self) { n in
                        if let photo = Bundle.main.path(forResource: "\(selected.id)-\(n)", ofType: "heic").flatMap(UIImage.init(contentsOfFile:)) {
                            Image(uiImage: photo).resizable().scaledToFit()
                                .frame(width: w * 438 / 500)
                                .accessibilityIdentifier("sample")
                        }
                    }
                }
                .padding(.top, max(topSafe + 54, 76))
                .padding(.bottom, max(bottomSafe + 96, 120))
                .frame(maxWidth: .infinity)
            }
            .overlay(alignment: .top) {
                HStack(spacing: 5) {
                    Text(selected.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    Text("·").foregroundStyle(.white.opacity(0.45))
                    Text(selected.vibe).font(.system(size: 12, weight: .regular)).foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 14).frame(height: 30)
                .background(Capsule().fill(Color.black.opacity(0.82)).stroke(Color.white.opacity(0.14), lineWidth: 0.75))
                .padding(.top, max(topSafe + 10, 20))
            }
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Text("Shoot with \(selected.name)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 22)
                        .frame(height: 44)
                        .background(Capsule().fill(Color.white))
                }
                .accessibilityLabel("Try")
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color(white: 0.18)))
                }
                .accessibilityLabel("Close samples")
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 16)
            .padding(.bottom, max(h * 34 / 1080, 24))
            .background(
                LinearGradient(colors: [.clear, .black.opacity(0.92), .black], startPoint: .top, endPoint: .bottom)
            )
        }
    }

    private var sections: [(String, [Look])] {
        let favs = Look.shelf.filter { favourites.contains($0.id) && (film == nil || $0.kind.film == film) }
        return (favs.isEmpty ? [] : [("FAVOURITES", favs)]) + Cameras.groups.filter { film == nil || $0.film == film }.map { ($0.film, $0.looks) }
    }

    private func cards(_ w: Double, _ h: Double) -> some View {
        let pad = 18.0, gap = 12.0
        let cols = w >= 620 ? 3 : 2
        let cardW = (w - pad * 2 - gap * Double(cols - 1)) / Double(cols)
        let cardH = cardW * 1.08
        let gridCols = Array(repeating: GridItem(.fixed(cardW), spacing: gap), count: cols)
        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(sections, id: \.0) { film, looks in
                    Text(film).font(.system(size: 13, weight: .semibold)).kerning(0.6).foregroundStyle(.white.opacity(0.65))
                        .padding(.leading, 4)
                        .frame(height: 18)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: gridCols, alignment: .leading, spacing: gap) {
                        ForEach(looks) { look in
                            lookCard(look, width: cardW, height: cardH, inFavourites: film == "FAVOURITES")
                        }
                    }
                    .padding(.top, 14)
                    .padding(.bottom, 28)
                }
            }
            .padding(.top, 16)
            .padding(.horizontal, pad)
            .padding(.bottom, 128)
        }
    }

    private func lookCard(_ look: Look, width: Double, height: Double, inFavourites: Bool) -> some View {
        let active = look.id == selected.id
        let locked = !isPro && !look.isFree
        let starred = favourites.contains(look.id)
        return ZStack(alignment: .topTrailing) {
            Button {
                if locked {
                    onSelectLocked?(look)
                    dismiss()
                } else {
                    selected = look
                    dismiss()
                }
            } label: {
                ZStack(alignment: .bottomLeading) {
                    let heroFile = Bundle.main.path(forResource: "card-\(look.id)", ofType: "heic")
                        ?? Bundle.main.path(forResource: "\(look.id)-\(look.heroSample)", ofType: "heic")
                    if let photo = heroFile.flatMap(UIImage.init(contentsOfFile:)) {
                        Image(uiImage: photo)
                            .resizable()
                            .scaledToFill()
                            .frame(width: width, height: height)
                            .clipped()
                    } else {
                        Color(white: 0.1).frame(width: width, height: height)
                    }
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.36),
                            .init(color: .black.opacity(0.68), location: 0.72),
                            .init(color: .black.opacity(0.94), location: 1.0),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(look.name)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            if active { Circle().fill(Color.tungsten).frame(width: 7, height: 7) }
                        }
                        Text(look.vibe)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 11)
                }
                .frame(width: width, height: height)
                .overlay(alignment: .topLeading) {
                    // Level with the star across the card.
                    HStack(spacing: 5) {
                        Text(look.year)
                            .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.92))
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                            .background(Capsule().fill(Color.black.opacity(0.72)).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75))
                        if locked {
                            Text("PRO")
                                .font(.system(size: 9.5, weight: .bold))
                                .tracking(0.4)
                                .foregroundStyle(Color.tungsten)
                                .padding(.horizontal, 6)
                                .frame(height: 20)
                                .background(Capsule().fill(Color.black.opacity(0.76)).strokeBorder(Color.tungsten.opacity(0.45), lineWidth: 0.75))
                        }
                    }
                    .environment(\.colorScheme, .dark)
                    .padding(.leading, 11)
                    .padding(.top, 16)
                }
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(active ? Color.tungsten : Color.white.opacity(0.1), lineWidth: active ? 1.5 : 0.75)
                )
                .contentShape(RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(look.name), \(look.vibe)")
            .accessibilityValue(active ? "Loaded" : (locked ? "Pro" : ""))
            .accessibilityIdentifier(inFavourites ? "fav-card-\(look.id)" : "card-\(look.id)")

            if let onToggleFavourite {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { onToggleFavourite(look.id) }
                } label: {
                    Image(systemName: starred ? "star.fill" : "star")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(starred ? Color(red: 1, green: 0.82, blue: 0.25) : .white)
                        .frame(width: 30, height: 30)
                        .background(
                            Circle()
                                .fill(Color.black.opacity(0.68))
                                .stroke(Color.white.opacity(0.24), lineWidth: 0.75)
                        )
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(starred ? "Unfavourite \(look.name)" : "Favourite \(look.name)")
                .accessibilityIdentifier(inFavourites ? "fav-star-\(look.id)" : "star-\(look.id)")
                .padding(4)
            }
        }
    }
}

struct CameraSettings: View {
    let look: Look
    @Binding var stamp: Bool
    @Binding var today: Bool
    @Binding var effects: Bool
    @Binding var volumeShutter: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(look.name) Options")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.bottom, 16)
            Text("Date stamp").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.82))
            if let style = look.stamp {
                HStack(spacing: 12) {
                    tile(on: !stamp, label: "No date stamp") { stamp = false } content: {
                        Image(systemName: "nosign").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                    }
                    tile(on: stamp, label: "Date stamp", wide: true) { stamp = true } content: {
                        if let digits = CameraSettings.sample(style) { Image(uiImage: digits).resizable().scaledToFit().frame(height: 12) }
                    }
                }
                .padding(.top, 12)
                VStack(alignment: .leading, spacing: 0) {
                    choice(on: !today, "Original photo date (for imports)") { today = false }
                    choice(on: today, "Today's date") { today = true }
                }
                .padding(.top, 8)
            } else {
                Text("Date stamp isn't available on \(look.name).").font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                    .padding(.top, 10)
                    .accessibilityIdentifier("no date back")
            }
            if look.hasEffects {
                Text("Film flaws").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.82))
                    .padding(.top, 16)
                HStack(spacing: 14) {
                    VStack(spacing: 6) {
                        tile(on: !effects, label: "No film flaws") { effects = false } content: {
                            Image(systemName: "nosign").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                        }
                        Text("Off").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                    }
                    VStack(spacing: 6) {
                        tile(on: effects, label: "Film flaws") { effects = true } content: {
                            Image(systemName: "sun.dust").font(.system(size: 18, weight: .medium)).foregroundStyle(.white)
                        }
                        Text("Leaks & dust").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.65))
                    }
                }
                .padding(.top, 12)
            }
            Divider().overlay(Color.white.opacity(0.1)).padding(.top, 16)
            Toggle(isOn: $volumeShutter) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Volume button shutter")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                    Text("Use Volume Up or Down to shoot")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.58))
                }
            }
            .tint(.white)
            .padding(.top, 14)
            .accessibilityIdentifier("volume-button-shutter-toggle")
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 22).padding(.top, 26)
        .presentationDetents([.height(look.hasEffects ? (look.stamp != nil ? 496 : 360) : 344)])
        .presentationBackground(Color(white: 0.09))
        .presentationCornerRadius(32)
        .presentationDragIndicator(.visible)
    }

    private func tile<C: View>(on: Bool, label: String, wide: Bool = false, _ action: @escaping () -> Void, @ViewBuilder content: () -> C) -> some View {
        Button(action: action) {
            content()
                .frame(width: wide ? 82 : 58, height: 58)
                .background(RoundedRectangle(cornerRadius: 14).fill(wide ? Color.black : Color.white.opacity(0.14)))
                .overlay(alignment: .bottomTrailing) {
                    if on {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(.black)
                            .frame(width: 19, height: 19).background(Circle().fill(.white))
                            .offset(x: 4, y: 4)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func choice(on: Bool, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    Circle().fill(on ? Color.white : Color.white.opacity(0.14)).frame(width: 17, height: 17)
                    if on { Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(.black) }
                }
                Text(label).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75))
            }
            .frame(minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    static func sample(_ style: Look.Stamp) -> UIImage? {
        let (text, colour) = Darkroom.stampText(style, Date())
        let digits = Segments.image(text, height: 48, colour: colour)
        return Darkroom.shared.cgImage(digits).map { UIImage(cgImage: $0) }
    }
}

extension Look.Kind {
    var film: String {
        switch self {
        case .disposable, .compact, .halfFrame, .slr, .rangefinder, .cine, .expired: "35MM FILM"
        case .twinLens, .toy: "120 FILM"
        case .instant: "INSTANT"
        case .digicam: "DIGITAL"
        }
    }
}
