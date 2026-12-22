import AVFoundation
import AVKit
import MoneyKit
import PhotosUI
import SwiftUI

struct CameraScreen: View {
    enum Panel { case tools, timer, focal, exposure, temperature, cameras, guides }
    enum ModalCover: Identifiable {
        case importing
        case lookStudio(LookStudio.Batch)
        case album
        case cameras(Cameras.Page)

        var id: String {
            switch self {
            case .importing: "importing"
            case .lookStudio(let b): "studio-\(b.id.uuidString)"
            case .album: "album"
            case .cameras(let p): "cameras-\(p.id)"
            }
        }
    }
    enum ActiveSheet: Identifiable {
        case settings, feedback, review, paywall(Look), guideInfo(CompositionGuide)
        var id: String {
            switch self {
            case .settings: "settings"
            case .feedback: "feedback"
            case .review: "review"
            case .paywall(let look): "paywall-\(look.id)"
            case .guideInfo(let guide): "guide-info-\(guide.id)"
            }
        }
    }

    @State private var studio = Studio()
    @State private var cover: ModalCover?
    @State private var pendingImport: [PhotosPickerItem]?
    @State private var pendingPaywallLook: Look?
    @State private var activeSheet: ActiveSheet?
    @State private var pendingReview = false
    @State private var flipping = false
    @State private var panel: Panel = ProcessInfo.processInfo.arguments.contains("-openGuides") ? .guides : .tools
    @State private var blink = false
    @State private var bolt: Bool?
    @State private var focus: CGPoint?
    @State private var pinchFrom: Double?
    @State private var pinched = Date.distantPast
    @State private var count: Int?
    @State private var countdown: UUID?
    @State private var lastDuoPosture: MoneyDuoPosture = .compact
    @AppStorage("grid") private var grid = false
    @AppStorage("level") private var level = false
    @AppStorage("fullScreen") private var fullScreen = true
    @AppStorage("autoZoomForGuides") private var autoZoomForGuides = true
    @AppStorage("volumeShutter") private var volumeShutter = true
    @AppStorage("favouriteGuides") private var favouriteGuidesRaw = ""
    @State private var activeGuide: CompositionGuide? = {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-guide"), i + 1 < args.count {
            return CompositionGuide.byID(args[i + 1])
        }
        return nil
    }()
    @State private var ghostExampleIndex: Int? = {
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-ghost"), i + 1 < args.count, let idx = Int(args[i + 1]) {
            return max(0, idx - 1)
        }
        return nil
    }()
    @State private var ghostOpacity: Double = 0.45
    @State private var guideToast: String?
    @State private var guideToastToken = UUID()
    @State private var showOnboarding = Onboarding.resetByLaunch
    @State private var toolsExpanded = ProcessInfo.processInfo.arguments.contains("-openGuides")
    @State private var deferredCamera = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @Environment(\.displayScale) private var scale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Enforces Halvi Pro gating: 8 signature cameras switch immediately free; the 3 specialty Pro cameras open the contextual paywall.
    private var gatedLookBinding: Binding<Look> {
        Binding(
            get: { studio.look },
            set: { next in
                if next.isFree || HalviTelemetry.isProUnlocked {
                    studio.look = next
                } else {
                    activeSheet = .paywall(next)
                }
            }
        )
    }

    var body: some View {
        cameraPresentation
            .moneyReviewPrompt(store: HalviTelemetry.store)
            .task {
                HalviTelemetry.review.recordActiveDay()
                await HalviTelemetry.store.refreshEntitlements()
                if !studio.look.isFree && !HalviTelemetry.isProUnlocked {
                    studio.look = Look.named("compact")
                }
            }
            .onChange(of: studio.saved) { old, new in
                handleSavedPhoto(old: old, new: new)
            }
    }

    private var isReviewBlocked: Bool {
        showOnboarding || activeSheet != nil || cover != nil
    }

    private func handleSavedPhoto(old: Int, new: Int) {
        guard new > old else { return }
        // Never ambush a photographer mid-shoot right after pressing the shutter;
        // persist deferred delight so exiting never burns the review prompt.
        if HalviTelemetry.review.armDeferredDelight() {
            pendingReview = true
        }
    }

    private func flushPendingReview() {
        guard !isReviewBlocked else { return }
        guard pendingReview || HalviTelemetry.review.hasDeferredDelight else { return }
        pendingReview = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !isReviewBlocked else { pendingReview = true; return }
            guard HalviTelemetry.review.consumeDeferredDelight() else { return }
            activeSheet = .review
        }
    }

    private var cameraPresentation: some View {
        cameraRoot
        .statusBarHidden()
        .allowsHitTesting(!showOnboarding)
        .accessibilityHidden(showOnboarding)
        .overlay {
            if showOnboarding {
                Onboarding { chosen, requestCamera in
                    studio.look = chosen
                    if !requestCamera && !Capture.simulated && AVCaptureDevice.authorizationStatus(for: .video) != .authorized {
                        deferredCamera = true
                    } else {
                        deferredCamera = false
                    }
                    withAnimation(MoneyOnboardingSpring.stage) { showOnboarding = false }
                }
                .duoCreaseSafe(padding: 12)
                .ignoresSafeArea()
                .transition(.moneyDepthBlur)
            }
        }
        .task(id: showOnboarding) {
            guard !showOnboarding, !deferredCamera else { return }
            await studio.start()
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-verifyCameraOrientation") {
                await studio.runHardwareOrientationAudit()
            }
            #endif
            #if targetEnvironment(simulator)
            let d = UserDefaults.standard
            if let favs = d.string(forKey: "shotFavourites") {
                studio.favouriteLooks = Set(favs.split(separator: ",").map(String.init))
            }
            if d.string(forKey: "shotPanel") == "cameras" { panel = .cameras }
            if let p = d.string(forKey: "shotPage"), let target = Cameras.Page(rawValue: p) { cover = .cameras(target) }
            #endif
        }
        .onChange(of: phase) { _, p in
            if p == .background || p == .inactive {
                count = nil
                countdown = nil
                if p == .background { studio.stop() }
            } else if p == .active, !showOnboarding, !deferredCamera {
                Task { await studio.start() }
            }
        }
        .fullScreenCover(item: $cover, onDismiss: handleCoverDismiss) { active in
            switch active {
            case .importing:
                Import { items in
                    if !items.isEmpty { pendingImport = items }
                }
            case .lookStudio(let batch):
                LookStudio(studio: studio, sources: batch.sources, initial: batch.initial)
                    .duoCreaseSafe(padding: 12)
                    .ignoresSafeArea()
            case .album:
                Album(studio: studio)
                    .duoCreaseSafe(padding: 12)
                    .ignoresSafeArea()
            case .cameras(let target):
                Cameras(
                    page: target,
                    selected: gatedLookBinding,
                    favourites: studio.favouriteLooks,
                    isPro: HalviTelemetry.isProUnlocked,
                    onSelectLocked: { lockedLook in pendingPaywallLook = lockedLook },
                    onToggleFavourite: { studio.toggleFavouriteLook($0) }
                )
            }
        }
        .onCameraCaptureEvent(
            isEnabled: volumeShutter && !showOnboarding && cover == nil && activeSheet == nil && phase == .active,
            primaryAction: { event in
                Timing.note("capture primary \(event.phase)")
                guard event.phase == .ended else { return }
                press()
            },
            secondaryAction: { event in
                Timing.note("capture secondary \(event.phase)")
                guard event.phase == .ended else { return }
                press()
            }
        )
        .sensoryFeedback(.impact(weight: .medium), trigger: studio.shutter)
        .sensoryFeedback(.selection, trigger: studio.look)
        .sensoryFeedback(.selection, trigger: count)
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .settings:
                CameraSettings(
                    look: studio.look,
                    stamp: $studio.stamp,
                    today: $studio.stampToday,
                    effects: $studio.effects,
                    volumeShutter: $volumeShutter
                )
                    .duoCreaseSafe(padding: 12)
            case .feedback:
                MoneyFeedbackSheet(store: HalviTelemetry.feedback, isPro: HalviTelemetry.store.isPro, theme: HalviTelemetry.config.theme)
                    .duoCreaseSafe(padding: 12)
            case .review:
                MoneyReviewFlowSheet(
                    appName: "Halvi",
                    feedbackURL: HalviTelemetry.supportURL,
                    appStoreID: "6836585219",
                    theme: HalviTelemetry.config.theme,
                    feedbackStore: HalviTelemetry.feedback,
                    isPro: HalviTelemetry.store.isPro,
                    onRated: { HalviTelemetry.review.markPrompted() },
                    onDismiss: { activeSheet = nil }
                )
                .duoCreaseSafe(padding: 12)
            case .paywall(let targetLook):
                Onboarding(paywallLook: targetLook) { resolved, _ in
                    activeSheet = nil
                    if HalviTelemetry.isProUnlocked {
                        studio.look = resolved
                    }
                }
                .ignoresSafeArea()
            case .guideInfo(let guide):
                CompositionGuideSheet(
                    guide: guide,
                    isFavourite: favouriteGuideIDs.contains(guide.id),
                    onToggleFavourite: { toggleFavouriteGuide(guide.id) },
                    onDismiss: { activeSheet = nil }
                )
                .duoCreaseSafe(padding: 12)
            }
        }
        .alert("Photos access is off", isPresented: Binding(
            get: { studio.photosDenied && cover == nil },
            set: { if !$0 { studio.photosDenied = false } }
        )) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Open the last photo in Halvi to share it. Allow access in Settings to save future photos to Photos.")
        }
        .alert(studio.failure ?? "", isPresented: Binding(
            get: { studio.failure != nil && cover == nil },
            set: { if !$0 { studio.failure = nil } }
        )) {
            Button("OK", role: .cancel) {}
        }
    }

    private func handleCoverDismiss() {
        if let locked = pendingPaywallLook {
            pendingPaywallLook = nil
            activeSheet = .paywall(locked)
            return
        }
        if let items = pendingImport {
            pendingImport = nil
            Task {
                let loaded = await studio.prepare(items: items)
                if !loaded.isEmpty {
                    cover = .lookStudio(LookStudio.Batch(sources: loaded, initial: studio.look))
                }
            }
            return
        }
        // Calm post-review moment after returning from Album or Look Studio
        flushPendingReview()
    }

    private var cameraRoot: some View {
        GeometryReader { safe in
            let safeInsets = safe.safeAreaInsets
            MoneyDuoStage(primaryFraction: 0.56, wideThreshold: 560, spacing: 14) { metrics in
                let hw = Studio.hardwareSafeArea
                darkroomPhoneWorkspace(
                    w: metrics.containerSize.width,
                    h: metrics.containerSize.height,
                    safeTop: max(safeInsets.top, hw.top),
                    safeBottom: max(safeInsets.bottom, hw.bottom)
                )
            } openFlat: { metrics in
                duoOpenFlatWorkspace(metrics: metrics, safe: safeInsets)
                    .onAppear { handleDuoPostureChange(.openFlat) }
            } bookVertical: { metrics in
                duoBookVerticalWorkspace(metrics: metrics, safe: safeInsets)
                    .onAppear { handleDuoPostureChange(.bookVertical) }
            } tabletopHorizontal: { metrics in
                duoTabletopWorkspace(metrics: metrics, safe: safeInsets)
                    .onAppear { handleDuoPostureChange(.tabletopHorizontal) }
            }
            .ignoresSafeArea()
        }
    }

    private func handleDuoPostureChange(_ next: MoneyDuoPosture) {
        guard lastDuoPosture != next else { return }
        lastDuoPosture = next
        if next == .tabletopHorizontal || next == .bookVertical {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: 0.72)
        }
    }

    private func darkroomPhoneWorkspace(w: Double, h: Double, safeTop: Double, safeBottom: Double) -> some View {
        let isDuoCover = w >= 430 && h <= 710
        let stageW = min(w, 520)
        let pillY = h - max(safeBottom, 4) - 22
        let bottom = isDuoCover
            ? h - max(safeBottom, 6) - 42
            : min(h * 747.0 / 844.0, pillY - 58)
        let tools = isDuoCover
            ? bottom - 68
            : min(h * 673.0 / 844.0, bottom - 68)
        let top = isDuoCover ? max(safeTop + 6, 12) : max(safeTop + 10, min(h * 84 / 844, safeTop + 20))
        let cardW = stageW - (isDuoCover ? 22 : 32)
        let cardH = isDuoCover
            ? max(240, tools - 32 - top)
            : min(cardW * 1.5, tools - h * 52 / 844 - top)
        return ZStack(alignment: .top) {
            Color.black
            card(CGSize(width: cardW, height: cardH), edgeToEdge: isDuoCover, showTopSettings: isDuoCover)
                .frame(width: cardW, height: cardH)
                .position(x: w / 2, y: top + cardH / 2)
            toolRow(stageW, duoTactile: isDuoCover)
                .frame(width: stageW, height: 50)
                .position(x: w / 2, y: tools)
            bottomRow(
                stageW,
                shutterDiameter: isDuoCover ? 74 : 72,
                monolineRightSymbol: isDuoCover ? "film.stack" : nil,
                monolineRightLabel: isDuoCover ? "Stocks" : nil
            )
            .frame(width: stageW, height: 84)
            .position(x: w / 2, y: bottom)
        }
        .onAppear { studio.card = cardW / cardH }
        .onChange(of: cardW / cardH) { _, r in studio.card = r }
    }

    private func press() {
        if count != nil { count = nil; return }
        guard studio.timer > 0 else { return fire() }
        guard studio.access == .allowed else { return }
        let run = UUID()
        countdown = run
        count = studio.timer
        Task {
            while let n = count, n > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard countdown == run, let left = count else { return }
                count = left - 1
            }
            if countdown == run, count == 0 { count = nil; fire() }
        }
    }

    private func fire() {
        studio.shoot()
        blink = true
        withAnimation(.easeOut(duration: 0.25)) { blink = false }
    }

    private func card(
        _ size: CGSize,
        showTopStockPill: Bool = true,
        showBottomPill: Bool = true,
        edgeToEdge: Bool = false,
        topTrailingInset: CGFloat = 0,
        showTopSettings: Bool = false
    ) -> some View {
        let share = studio.share
        let field = Framing.field
        let k = fullScreen ? min(size.width / (field * share.short), size.height / share.long) : max(size.width / field, size.height)
        let frame = CGSize(width: k * field * share.short, height: k * share.long)
        let activeFrame: CGSize = edgeToEdge
            ? size
            : (fullScreen ? CGSize(width: min(size.width, frame.width), height: min(size.height, frame.height)) : size)
        // The top HUD sits inside the photo frame so its hairline never runs through a control.
        let inset = edgeToEdge
            ? CGSize.zero
            : CGSize(
                width: max(0, (size.width - (fullScreen ? activeFrame.width : frame.width)) / 2),
                height: max(0, (size.height - (fullScreen ? activeFrame.height : frame.height)) / 2)
            )
        let viewfinderPaused = showOnboarding || cover != nil || phase != .active
        return ZStack {
            Viewfinder(source: studio.source, look: studio.look, stamp: false, share: share, fill: fullScreen,
                       aspectFill: edgeToEdge,
                       paused: viewfinderPaused,
                       onPreviewLayer: { layer, orientation in
                           studio.capture.attachPreviewLayer(layer, interfaceOrientation: orientation)
                       })
                .overlay(Color.white.opacity(blink ? 0.85 : 0))
                .frame(width: activeFrame.width, height: activeFrame.height)
                .clipShape(RoundedRectangle(cornerRadius: 22))
                .accessibilityElement()
                .accessibilityIdentifier("viewfinder")
                .accessibilityValue(studio.look.id)
            if !fullScreen {
                RoundedRectangle(cornerRadius: 14).stroke(Color.white, lineWidth: 1.5)
                    .frame(width: frame.width, height: frame.height)
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityIdentifier("card frame")
            }
            if let g = activeGuide {
                CompositionOverlayView(
                    guide: g,
                    ghostExampleIndex: ghostExampleIndex,
                    ghostOpacity: ghostOpacity
                )
                .frame(width: min(frame.width, size.width), height: min(frame.height, size.height))
            } else if grid {
                Thirds().stroke(Color.white.opacity(0.45), lineWidth: 0.6)
                    .frame(width: min(frame.width, size.width), height: min(frame.height, size.height))
                    .allowsHitTesting(false)
                    .accessibilityElement()
                    .accessibilityIdentifier("card grid")
            }
            if (level || activeGuide?.prefersFlatLayLevel == true) && !viewfinderPaused {
                Level(
                    width: min(frame.width, size.width),
                    showHorizon: level,
                    showFlatLayCrosshair: level || activeGuide?.prefersFlatLayLevel == true
                )
            }
            Text("\(Framing.mm(studio.focal))mm")
                .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                .offset(y: -frame.height / 2 - 14)
                .opacity(fullScreen ? 0 : 1)
                .accessibilityIdentifier("focal length")
            if let f = focus {
                RoundedRectangle(cornerRadius: 3).stroke(Color.yellow, lineWidth: 1.5)
                    .frame(width: 72, height: 72).position(f).allowsHitTesting(false)
            }
            if let bolt {
                Image(systemName: bolt ? "bolt" : "bolt.slash").font(.system(size: 44, weight: .light)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.4), radius: 6)
                    .transition(.opacity).allowsHitTesting(false)
            }
            if let count, count > 0 {
                Text("\(count)").font(.system(size: 96, weight: .light)).monospacedDigit().foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.4), radius: 8)
                    .contentTransition(.numericText(countsDown: true))
                    .accessibilityIdentifier("countdown")
            }
            if studio.access == .denied {
                VStack(spacing: 12) {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    } label: {
                        Text("Allow the camera in Settings")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 22)
                            .frame(height: 48)
                            .background(Capsule().fill(.white))
                    }
                    Button {
                        cover = .importing
                    } label: {
                        Label("Develop a Photo", systemImage: "photo.on.rectangle.angled")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .frame(height: 44)
                            .background(Capsule().fill(.white.opacity(0.16)))
                            .overlay(Capsule().stroke(.white.opacity(0.28), lineWidth: 1))
                    }
                    .accessibilityIdentifier("camera denied import")
                }
            } else if deferredCamera && studio.access == .unknown {
                VStack(spacing: 12) {
                    Button {
                        deferredCamera = false
                        Task { await studio.start() }
                    } label: {
                        Text("Enable Camera")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 22)
                            .frame(height: 48)
                            .background(Capsule().fill(.white))
                    }
                    .accessibilityIdentifier("enable camera")
                    Button {
                        cover = .importing
                    } label: {
                        Label("Develop a Photo", systemImage: "photo.on.rectangle.angled")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 20)
                            .frame(height: 44)
                            .background(Capsule().fill(.white.opacity(0.16)))
                            .overlay(Capsule().stroke(.white.opacity(0.28), lineWidth: 1))
                    }
                    .accessibilityIdentifier("camera deferred import")
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .contentShape(Rectangle())
        .onTapGesture { p in
            if panel != .tools { withAnimation(.snappy(duration: 0.2)) { panel = .tools }; return }
            guard !Capture.simulated else { return }
            let sw = k * field, sh = k
            studio.capture.focus(at: CGPoint(x: (p.x + (sw - size.width) / 2) / sw, y: (p.y + (sh - size.height) / 2) / sh))
            focus = p
            Task { try? await Task.sleep(for: .seconds(1.2)); if focus == p { withAnimation { focus = nil } } }
        }
        .gesture(MagnifyGesture().onChanged { v in
            let from = pinchFrom ?? studio.focal
            pinchFrom = from
            studio.focus(from * v.magnification, persist: false)
        }.onEnded { _ in
            pinchFrom = nil
            studio.persistFocal()
        })
        .overlay(alignment: .top) {
            HStack(spacing: 8) {
                if showTopSettings {
                    Button { activeSheet = .settings } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(obsidian(Circle()))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Camera settings")
                } else {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            toolsExpanded.toggle()
                            panel = .tools
                        }
                    } label: {
                        Image(systemName: toolsExpanded ? "chevron.up" : "slider.horizontal.3")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(obsidian(Circle()))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Camera tools")
                    .accessibilityValue(toolsExpanded ? "Expanded" : "Collapsed")
                }
                Spacer(minLength: 0)
                if showTopStockPill {
                    Button { toggle(.cameras) } label: {
                        StockTag(look: studio.look, size: 12.5)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .frame(minHeight: 30)
                            .background(obsidian(Capsule()))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(studio.look.name), \(studio.look.vibe)")
                    .accessibilityIdentifier("look pill")
                }
                Spacer(minLength: 0)
                Menu {
                    Group {
                        Toggle(isOn: $grid) {
                            Label("Assistive Grid", systemImage: "grid")
                        }
                        .accessibilityValue(grid ? "on" : "off")
                        Toggle(isOn: $level) {
                            Label("Level", systemImage: "level")
                        }
                        .accessibilityValue(level ? "on" : "off")
                        Toggle(isOn: $autoZoomForGuides) {
                            Label("Auto-Zoom for Guides", systemImage: "scope")
                        }
                        .accessibilityValue(autoZoomForGuides ? "on" : "off")
                        Button { fullScreen.toggle() } label: {
                            Label("Viewfinder Frame", systemImage: fullScreen ? "rectangle.portrait.arrowtriangle.2.outward" : "rectangle.portrait.center.inset.filled")
                            Text(fullScreen ? "Full Screen" : "True Aspect")
                        }
                        .accessibilityValue(fullScreen ? "Full Screen" : "True Aspect")
                    }
                    .menuActionDismissBehavior(.disabled)
                    Divider()
                    Button { activeSheet = .settings } label: {
                        Label("Camera Settings", systemImage: "slider.horizontal.3")
                    }
                    .menuActionDismissBehavior(.enabled)
                    Button {
                        count = nil
                        countdown = nil
                        panel = .tools
                        showOnboarding = true
                    } label: {
                        Label("Try film looks", systemImage: "camera.filters")
                    }
                    Button { activeSheet = .feedback } label: {
                        Label {
                            Text(MoneyStrings.forLocale().sendFeedback)
                        } icon: {
                            Image(systemName: "bubble.left.and.bubble.right")
                        }
                    }
                    .menuActionDismissBehavior(.enabled)
                    .accessibilityIdentifier("message-developer")
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(obsidian(Circle()))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More")
            }
            .padding(.leading, max(inset.width, 10) + 6)
            .padding(.trailing, max(max(inset.width, 10) + 6, topTrailingInset))
            .padding(.top, inset.height + 4)
        }
        .overlay(alignment: .trailing) {
            if let g = activeGuide {
                VStack(spacing: 10) {
                    Button { activeSheet = .guideInfo(g) } label: {
                        Image(systemName: "info")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(obsidian(Circle()))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("guide info button")
                    .accessibilityLabel("Composition guide tips")

                    Button { toggleFavouriteGuide(g.id) } label: {
                        let fav = favouriteGuideIDs.contains(g.id)
                        Image(systemName: fav ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(fav ? Color.tungsten : .white.opacity(0.9))
                            .frame(width: 34, height: 34)
                            .background(obsidian(Circle()))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("guide favourite button")
                    .accessibilityLabel("Favourite composition guide")
                }
                .padding(.trailing, max(max(inset.width, 8) + 4, topTrailingInset))
                .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if showBottomPill {
                VStack(spacing: 8) {
                    if let toast = guideToast {
                        Text(toast)
                            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: 30)
                            .background(obsidian(Capsule()))
                            .allowsHitTesting(false)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    if panel == .cameras {
                        pages
                    } else if panel == .guides, let g = activeGuide {
                        CompositionGhostBar(
                            exampleCount: g.exampleResources.count,
                            selectedExample: $ghostExampleIndex,
                            opacity: $ghostOpacity
                        )
                    } else if showTopSettings || toolsExpanded {
                        chips
                    }
                }
                .padding(.bottom, inset.height + 13)
            }
        }
        .overlay {
            if studio.importing > 0 {
                ZStack {
                    Color.black
                    ProgressView().controlSize(.large).tint(.white)
                }
                .accessibilityElement()
                .accessibilityIdentifier("developing")
                .accessibilityValue("\(studio.importing)")
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .stroke(Color.white.opacity(0.11), lineWidth: 0.75)
                .frame(width: activeFrame.width, height: activeFrame.height)
                .allowsHitTesting(false)
        }
        .animation(.smooth(duration: 0.25), value: studio.look)
        .animation(.smooth(duration: 0.2), value: studio.focal)
    }

    /// The viewfinder's chrome: high-contrast obsidian glass with a crisp machined rim.
    private func obsidian(_ shape: some InsettableShape) -> some View {
        shape.fill(Color.black.opacity(0.74)).strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
    }

    /// The optical bar: colour temperature, focal length and exposure on one readout. A segment lights tungsten off
    /// its default, and carries an index mark while its control is open.
    private var chips: some View {
        HStack(spacing: 0) {
            Button { toggle(.temperature) } label: {
                segment(lit: studio.kelvin != nil, open: panel == .temperature) {
                    Image(systemName: "thermometer.medium").font(.system(size: 13, weight: .medium))
                    if let kelvin = studio.kelvin {
                        Text(verbatim: "\(Int(kelvin))K")
                    } else {
                        Text("Auto")
                    }
                }
            }
            .accessibilityLabel("Color temperature")
            .accessibilityValue(studio.kelvin.map { "\(Int($0)) K" } ?? "auto")
            seam
            Button { toggle(.focal) } label: {
                segment(lit: false, open: panel == .focal) { Text("\(Framing.mm(studio.focal))mm") }
            }
            .accessibilityLabel("Focal length")
            .accessibilityValue("\(Framing.mm(studio.focal)) mm")
            seam
            Button { toggle(.exposure) } label: {
                segment(lit: abs(studio.bias) >= 0.05, open: panel == .exposure) {
                    Image(systemName: "plus.forwardslash.minus").font(.system(size: 12, weight: .medium))
                    Text("\(Exposure.text(studio.bias)) EV")
                }
            }
            .accessibilityLabel("Exposure")
            .accessibilityValue("\(Exposure.text(studio.bias)) EV")
        }
        .padding(.horizontal, 4)
        .background(obsidian(Capsule()).padding(.vertical, 3))
    }

    private func segment(lit: Bool, open: Bool, @ViewBuilder _ readout: () -> some View) -> some View {
        HStack(spacing: 4) { readout() }
            .font(.caption.weight(.semibold)).monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.78)
            .foregroundStyle(lit || open ? Color.tungsten : .white)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(minWidth: 44, minHeight: 44)
            .overlay(alignment: .bottom) {
                if open { Capsule().fill(Color.tungsten).frame(width: 12, height: 1.5).padding(.bottom, 7) }
            }
            .contentShape(Rectangle())
    }

    private var seam: some View {
        Rectangle().fill(Color.white.opacity(0.14)).frame(width: 0.5, height: 16)
    }

    private var pages: some View {
        HStack(spacing: 8) {
            Button { cover = .cameras(.samples) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    Text("Samples").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 12).frame(height: 34)
                .background(obsidian(Capsule()))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Samples")
            Button { cover = .cameras(.list) } label: {
                HStack(spacing: 5) {
                    Image(systemName: "square.grid.2x2").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    Text("All").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 12).frame(height: 34)
                .background(obsidian(Capsule()))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("List")
        }
        .transition(.opacity)
    }

    private func toggle(_ p: Panel) {
        withAnimation(.snappy(duration: 0.2)) { panel = panel == p ? .tools : p }
    }

    @ViewBuilder private func toolRow(_ w: Double, duoTactile: Bool = false) -> some View {
        Group {
            switch panel {
            case .tools: tools(w, duoTactile: duoTactile)
            case .timer: timerRow
            case .focal: focalRow
            case .exposure: Exposure(value: $studio.bias)
            case .temperature: Temperature(kelvin: $studio.kelvin)
            case .cameras:
                CameraStrip(selected: gatedLookBinding, favourites: studio.favouriteLooks)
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
            case .guides:
                CompositionGuideStrip(
                    selected: activeGuide,
                    favourites: favouriteGuideIDs,
                    isProUnlocked: HalviTelemetry.isProUnlocked,
                    onSelect: { selectGuide($0) },
                    onClose: { withAnimation(.snappy(duration: 0.2)) { panel = .tools } }
                )
            }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private func tools(_ w: Double, duoTactile: Bool = false) -> some View {
        if duoTactile {
            return AnyView(
                HStack(spacing: 12) {
                    tabletopIconBtn(systemImage: "photo.badge.plus", label: "Develop again") {
                        cover = .importing
                    }
                    tabletopIconBtn(
                        systemImage: "squareshape.split.3x3",
                        label: "Composition Guides",
                        lit: activeGuide != nil || panel == .guides
                    ) {
                        toggle(.guides)
                    }
                    .accessibilityIdentifier("composition guides toggle")
                    Button { toggle(.timer) } label: {
                        Group {
                            if studio.timer > 0 {
                                Text("\(studio.timer)s").font(.system(size: 14, weight: .semibold)).monospacedDigit().foregroundStyle(Color.tungsten)
                            } else {
                                Image(systemName: "stopwatch").font(.system(size: 18, weight: .medium)).foregroundStyle(.white.opacity(0.92))
                            }
                        }
                        .frame(width: 44, height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.white.opacity(0.08))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.8))
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Timer")
                    .accessibilityValue(studio.timer > 0 ? "\(studio.timer) seconds" : "off")

                    tabletopIconBtn(
                        systemImage: studio.flash ? "bolt.fill" : "bolt.slash",
                        label: "Flash",
                        lit: studio.flash,
                        disabled: !studio.capture.hasFlash && !Capture.simulated
                    ) {
                        studio.flash.toggle()
                        let on = studio.flash
                        withAnimation(.easeOut(duration: 0.15)) { bolt = on }
                        Task {
                            try? await Task.sleep(for: .seconds(0.8))
                            if bolt == on { withAnimation(.easeIn(duration: 0.3)) { bolt = nil } }
                        }
                    }

                    tabletopIconBtn(
                        systemImage: "arrow.triangle.2.circlepath",
                        label: "Switch camera",
                        disabled: flipping
                    ) {
                        guard !Capture.simulated, !flipping else { return }
                        flipping = true
                        Task { defer { flipping = false }; await studio.flip() }
                    }
                }
                .padding(.horizontal, 12)
            )
        }
        let step = w * 68.0 / 390
        return AnyView(HStack(spacing: 0) {
            if toolsExpanded {
                Button { cover = .importing } label: {
                    Image(systemName: "photo.badge.plus").font(.system(size: 20, weight: .light)).foregroundStyle(.white)
                        .frame(width: step, height: 44)
                }
                .accessibilityLabel("Develop again")
                Button { toggle(.guides) } label: {
                    Image(systemName: "squareshape.split.3x3")
                        .font(.system(size: 19, weight: activeGuide != nil ? .medium : .light))
                        .foregroundStyle(activeGuide != nil ? Color.tungsten : .white)
                        .frame(width: step, height: 44)
                }
                .accessibilityIdentifier("composition guides toggle")
                .accessibilityLabel("Composition Guides")
                .accessibilityValue(activeGuide?.title ?? "off")
            }
            if toolsExpanded || studio.timer > 0 {
                Button { toggle(.timer) } label: {
                    Group {
                        if studio.timer > 0 {
                            Text("\(studio.timer)s").font(.system(size: 17, weight: .medium)).monospacedDigit().foregroundStyle(Color.tungsten)
                        } else {
                            Image(systemName: "stopwatch").font(.system(size: 21, weight: .light)).foregroundStyle(.white)
                        }
                    }
                    .frame(width: step, height: 44)
                }
                .accessibilityLabel("Timer")
                .accessibilityValue(studio.timer > 0 ? "\(studio.timer) seconds" : "off")
            }
            Button {
                studio.flash.toggle()
                let on = studio.flash
                withAnimation(.easeOut(duration: 0.15)) { bolt = on }
                Task {
                    try? await Task.sleep(for: .seconds(0.8))
                    if bolt == on { withAnimation(.easeIn(duration: 0.3)) { bolt = nil } }
                }
            } label: {
                Image(systemName: studio.flash ? "bolt.fill" : "bolt.slash")
                    .font(.system(size: 21, weight: .light))
                    .foregroundStyle(studio.flash ? Color.tungsten : .white)
                    .frame(width: step, height: 44)
            }
            .disabled(!studio.capture.hasFlash && !Capture.simulated)
            .accessibilityLabel("Flash")
            .accessibilityValue(studio.flash ? "on" : "off")
            Button {
                guard !flipping else { return }
                flipping = true
                Task {
                    defer { flipping = false }
                    await studio.flip()
                }
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 21, weight: .light)).foregroundStyle(.white)
                    .frame(width: step, height: 44)
            }
            .disabled(Capture.simulated || flipping)
            .accessibilityLabel("Switch camera")
        })
    }

    private var timerRow: some View {
        HStack(spacing: 6) {
            ForEach([0, 3, 10], id: \.self) { s in
                let on = studio.timer == s
                Button {
                    studio.timer = s
                    withAnimation(.snappy(duration: 0.2)) { panel = .tools }
                } label: {
                    Group {
                        if s == 0 { Image(systemName: "nosign").font(.system(size: 16, weight: .medium)) } else { Text("\(s)s").font(.system(size: 15, weight: .medium)) }
                    }
                    .foregroundStyle(on ? .black : .white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(on ? Color.white : Color.white.opacity(0.16)))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel(s == 0 ? "No timer" : "\(s) seconds")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            Button {
                withAnimation(.snappy(duration: 0.2)) { panel = .tools }
            } label: {
                Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.white.opacity(0.78))
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(0.12)))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close timer")
        }
    }

    private var focalRow: some View {
        let recommendedPreset: Double? = activeGuide.flatMap { g in
            studio.presets.min { abs($0 - g.recommendedFocalMM) < abs($1 - g.recommendedFocalMM) }
        }
        return HStack(spacing: 8) {
            ForEach(studio.presets, id: \.self) { f in
                let on = abs(studio.focal - f) < 0.5
                let isRecommended = recommendedPreset.map { abs($0 - f) < 0.5 } ?? false
                let lens = studio.lenses.first { abs($0 * 24 - f) < 0.5 }
                Button { studio.focus(f) } label: {
                    VStack(spacing: 3) {
                        Text(Framing.mm(f)).font(.system(size: 15, weight: .medium)).monospacedDigit()
                            .foregroundStyle(on ? .black : .white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(on ? Color.white : Color.white.opacity(0.16)))
                            .overlay {
                                if isRecommended {
                                    Circle().strokeBorder(Color.tungsten, lineWidth: 1.6)
                                }
                            }
                        Text(lens.map { CameraScreen.factor($0) + "×" } ?? " ")
                            .font(.system(size: 9, weight: .semibold)).foregroundStyle(isRecommended ? Color.tungsten : .white.opacity(0.6))
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("focal-\(Framing.mm(f))")
                .accessibilityLabel("\(Framing.mm(f)) mm")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .offset(y: 7)
    }

    private var favouriteGuideIDs: Set<String> {
        Set(favouriteGuidesRaw.split(separator: ",").map(String.init).filter { !$0.isEmpty })
    }

    private func toggleFavouriteGuide(_ id: String) {
        var set = favouriteGuideIDs
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        favouriteGuidesRaw = set.sorted().joined(separator: ",")
    }

    private func selectGuide(_ guide: CompositionGuide?) {
        guard let guide else {
            withAnimation(.snappy(duration: 0.2)) {
                activeGuide = nil
                ghostExampleIndex = nil
                guideToast = nil
            }
            return
        }
        guard guide.isFree || HalviTelemetry.isProUnlocked else {
            activeSheet = .paywall(Look.named("cine"))
            return
        }
        withAnimation(.snappy(duration: 0.2)) {
            activeGuide = guide
            if let idx = ghostExampleIndex, !guide.exampleResources.indices.contains(idx) {
                ghostExampleIndex = nil
            }
        }
        if autoZoomForGuides {
            let nearest = studio.presets.min { abs($0 - guide.recommendedFocalMM) < abs($1 - guide.recommendedFocalMM) } ?? guide.recommendedFocalMM
            studio.focus(nearest)
            let token = UUID()
            guideToastToken = token
            withAnimation(.easeOut(duration: 0.18)) {
                guideToast = "\(Framing.mm(nearest))mm applied · \(guide.shortName)"
            }
            Task {
                try? await Task.sleep(for: .seconds(1.8))
                if guideToastToken == token {
                    withAnimation(.easeIn(duration: 0.25)) { guideToast = nil }
                }
            }
        }
    }

    static func factor(_ z: Double) -> String {
        let s = abs(z - z.rounded()) < 0.05 ? String(format: "%.0f", z) : String(format: "%.1f", z)
        return s.hasPrefix("0.") ? String(s.dropFirst()) : s
    }

    private func bottomRow(
        _ w: Double,
        shutterDiameter: CGFloat = 72,
        monolineRightSymbol: String? = nil,
        monolineRightLabel: String? = nil
    ) -> some View {
        let tileSide: CGFloat = monolineRightSymbol != nil ? 62 : 65
        let edgeOffset: CGFloat = monolineRightSymbol != nil ? 36 + tileSide / 2 : 38 + 32.5
        return ZStack {
            Button { if !studio.prints.isEmpty { cover = .album } } label: {
                ZStack {
                    if let p = studio.prints.first {
                        Thumb(print: p, px: Int(tileSide * scale)).frame(width: tileSide, height: tileSide)
                    } else {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.09))
                            .overlay(
                                VStack(spacing: 3) {
                                    Image(systemName: "photo.stack")
                                        .font(.system(size: monolineRightLabel != nil ? 17 : 20, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.90))
                                    if monolineRightLabel != nil {
                                        Text("Roll")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.white.opacity(0.76))
                                    }
                                }
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.9)
                            )
                            .frame(width: tileSide, height: tileSide)
                    }
                    if studio.developing > 0 { ProgressView().tint(.white) }
                }
                .frame(width: tileSide, height: tileSide)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Last photo")
            .accessibilityValue("\(studio.saved) saved")
            .position(x: edgeOffset, y: 42)
            shutterButton(diameter: shutterDiameter)
                .position(x: w / 2, y: 42)
            Button {
                if monolineRightSymbol != nil {
                    cover = .cameras(.list)
                } else {
                    toggle(.cameras)
                }
            } label: {
                if panel == .cameras {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color(white: 0.18)))
                        .frame(width: 72, height: 72)
                        .contentShape(Rectangle())
                } else if let monolineRightSymbol {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.09))
                        .overlay(
                            VStack(spacing: 3) {
                                Image(systemName: monolineRightSymbol)
                                    .font(.system(size: monolineRightLabel != nil ? 17 : 20, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.92))
                                if let monolineRightLabel {
                                    Text(monolineRightLabel)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.76))
                                }
                            }
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.9)
                        )
                        .frame(width: tileSide, height: tileSide)
                        .contentShape(Rectangle())
                } else {
                    CameraBody(kind: studio.look.kind)
                        .frame(width: 66, height: 48)
                        .frame(width: 72, height: 72)
                        .contentShape(Rectangle())
                }
            }
            .accessibilityLabel("Camera")
            .accessibilityValue(studio.look.name)
            .position(x: monolineRightSymbol != nil ? w - edgeOffset : w - 32 - 33, y: 42)
        }
    }

    private var settingsPill: some View {
        Button { activeSheet = .settings } label: {
            Capsule().fill(Color(white: 0.17)).frame(width: 36, height: 22)
                .overlay(Image(systemName: "slider.horizontal.3").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white))
                .frame(width: 56, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Camera settings")
    }

    /// Precision brushed metallic white-to-silver shutter release (crimson while self-timer counts down).
    private func shutterButton(diameter: CGFloat = 72) -> some View {
        let inner = diameter - 9
        let outerRing = AngularGradient(
            gradient: Gradient(colors: [
                Color(white: 0.98),
                Color(white: 0.72),
                Color(white: 0.92),
                Color(white: 0.62),
                Color(white: 0.96),
                Color(white: 0.76),
                Color(white: 0.98),
            ]),
            center: .center
        )
        let discGrad = LinearGradient(
            colors: [
                Color.white,
                Color(red: 0.93, green: 0.94, blue: 0.96),
                Color(red: 0.80, green: 0.82, blue: 0.86),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        return Button(action: press) {
            ZStack {
                Circle()
                    .strokeBorder(outerRing, lineWidth: 3)
                    .frame(width: diameter, height: diameter)
                Group {
                    if count == nil {
                        Circle().fill(discGrad)
                    } else {
                        Circle().fill(Color(red: 0.86, green: 0.14, blue: 0.16))
                    }
                }
                .overlay(
                    Circle().strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.95), .black.opacity(0.24)], startPoint: .top, endPoint: .bottom),
                        lineWidth: 1
                    )
                )
                .frame(width: inner, height: inner)
            }
            .frame(width: max(diameter + 8, 80), height: max(diameter + 8, 80))
            .animation(.easeOut(duration: 0.15), value: count == nil)
        }
        .buttonStyle(Press())
        .disabled(studio.access != .allowed)
        .accessibilityLabel("Shutter")
    }

    // MARK: - iPhone Duo 4-Posture Workspaces (MoneyDuoStage)

    /// Open Flat (~180°, 951x669pt): Full-bleed dual-canvas darkroom studio with zero right-edge dead trench.
    /// Surfaces bleed cleanly across `.trailing`; only top-trailing header chrome clears `metrics.trailingOcclusionInset`.
    private func duoOpenFlatWorkspace(metrics: MoneyDuoMetrics, safe: EdgeInsets) -> some View {
        let padV = max(14, min(safe.top, 20))
        let padL = max(14, min(safe.leading, 20))
        let occRight = max(14, metrics.trailingOcclusionInset > 0 ? metrics.trailingOcclusionInset + 8 : 14)
        let leftW = max(320, metrics.primarySize.width - padL)
        let leftH = max(320, metrics.containerSize.height - padV * 2)
        return ZStack {
            Color.black.ignoresSafeArea()
            HStack(spacing: 14) {
                card(
                    CGSize(width: leftW, height: leftH),
                    showTopStockPill: false,
                    edgeToEdge: true,
                    showTopSettings: true
                )
                .frame(width: leftW, height: leftH)
                .padding(.leading, padL)
                .padding(.vertical, padV)
                .onAppear { studio.card = leftW / leftH }
                .onChange(of: leftW / leftH) { _, r in studio.card = r }

                duoRightConsole(
                    width: max(300, metrics.secondarySize.width - 14),
                    height: metrics.containerSize.height - padV * 2,
                    topTrailingClearance: occRight,
                    postureTag: nil,
                    showFocalRow: false
                )
                .padding(.trailing, 14)
                .padding(.vertical, padV)
            }
            .frame(width: metrics.containerSize.width, height: metrics.containerSize.height)
        }
    }

    /// Book Vertical (~95°-135°, vertical crease): Physical spine splits Left optical viewfinder & Right film console.
    private func duoBookVerticalWorkspace(metrics: MoneyDuoMetrics, safe: EdgeInsets) -> some View {
        let padV = max(14, min(safe.top, 20))
        let padL = max(14, min(safe.leading, 20))
        let occRight = max(14, metrics.trailingOcclusionInset > 0 ? metrics.trailingOcclusionInset + 8 : 14)
        let leftW = max(260, metrics.primarySize.width - padL)
        let leftH = max(320, metrics.containerSize.height - padV * 2)
        let rightW = max(260, metrics.secondarySize.width - 14)
        return ZStack {
            Color.black.ignoresSafeArea()
            HStack(spacing: metrics.creaseGap) {
                card(
                    CGSize(width: leftW, height: leftH),
                    showTopStockPill: false,
                    edgeToEdge: true,
                    showTopSettings: true
                )
                .frame(width: leftW, height: leftH)
                .padding(.leading, padL)
                .padding(.vertical, padV)
                .onAppear { studio.card = leftW / leftH }
                .onChange(of: leftW / leftH) { _, r in studio.card = r }

                duoRightConsole(
                    width: rightW,
                    height: metrics.containerSize.height - padV * 2,
                    topTrailingClearance: occRight,
                    postureTag: nil,
                    showFocalRow: true
                )
                .padding(.trailing, 14)
                .padding(.vertical, padV)
            }
            .frame(width: metrics.containerSize.width, height: metrics.containerSize.height)
        }
    }

    /// Tabletop Horizontal (~90°-125°, horizontal crease): Halvi's bespoke Tripod-Free Tabletop Viewfinder (top angled plane)
    /// + Pro Tactile Hardware Control Deck (bottom flat plane) with 1-tap self-timer, focal pills, exposure/WB dials & filmstrip.
    private func duoTabletopWorkspace(metrics: MoneyDuoMetrics, safe: EdgeInsets) -> some View {
        let basePad: CGFloat = 14
        let padX = max(basePad, max(safe.leading, safe.trailing))
        let topInset = max(basePad, min(safe.top, 20))
        let botInset = max(basePad, min(safe.bottom, 20))
        let occRight = max(basePad, metrics.trailingOcclusionInset > 0 ? metrics.trailingOcclusionInset + 8 : basePad)
        let finderW = max(320, metrics.containerSize.width - padX * 2)
        let seam = max(basePad, min(22, metrics.creaseGap))
        let totalAvail = max(360, metrics.containerSize.height - topInset - botInset - seam)
        let finderH = max(180, totalAvail * 0.50)
        let deckH = max(180, totalAvail - finderH)
        return ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: seam) {
                // Top angled plane: 100% pure unobstructed tripod-free live Metal viewfinder (consistent top-left Settings + top-right More)
                card(
                    CGSize(width: finderW, height: finderH),
                    showTopStockPill: false,
                    showBottomPill: false,
                    edgeToEdge: true,
                    topTrailingInset: occRight,
                    showTopSettings: true
                )
                .frame(width: finderW, height: finderH)
                .padding(.top, topInset)
                .padding(.horizontal, padX)
                .onAppear { studio.card = finderW / finderH }
                .onChange(of: finderW / finderH) { _, r in studio.card = r }

                // Bottom flat plane: Pro Tactile Hardware Control Deck resting flat on the desk
                duoTabletopControlDeck(width: finderW, height: deckH)
                    .frame(width: finderW, height: deckH)
                    .padding(.horizontal, padX)
                    .padding(.bottom, botInset)
            }
            .frame(width: metrics.containerSize.width, height: metrics.containerSize.height)
        }
    }

    private func duoTabletopControlDeck(width: CGFloat, height: CGFloat) -> some View {
        let inset: CGFloat = 18
        let cardGap: CGFloat = 10
        // Exact 4 complete unclipped cards aligned 1:1 with the uniform 18pt deck inset (scrollable across all 11 stocks)
        let cardW = max(124, floor((width - inset * 2 - cardGap * 3) / 4))
        let stripH = max(106, min(142, height * 0.34))
        return VStack(spacing: 0) {
            // Row 0: Stock header + 1-tap Tripod-Free Self-Timer
            HStack(alignment: .center, spacing: 10) {
                HStack(spacing: 6) {
                    Text(studio.look.name)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(studio.look.year)
                        .font(.system(size: 13.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.tungsten)
                }
                Text("·")
                    .foregroundStyle(.white.opacity(0.65))
                Text(studio.look.vibe)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.84))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button { cover = .cameras(.list) } label: {
                    HStack(spacing: 4) {
                        Text("All 11")
                            .font(.system(size: 12.5, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.horizontal, 11)
                    .frame(height: 32)
                    .background(Capsule().fill(Color.white.opacity(0.08)).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("All 11 film stocks")
                // 1-tap Tripod-Free Self-Timer segmented capsule (Off · 3s · 10s)
                HStack(spacing: 3) {
                    Image(systemName: "stopwatch")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(studio.timer > 0 ? Color.tungsten : .white.opacity(0.72))
                        .padding(.leading, 9)
                    ForEach([0, 3, 10], id: \.self) { s in
                        let on = studio.timer == s
                        Button { studio.timer = s } label: {
                            Text(s == 0 ? "Off" : "\(s)s")
                                .font(.system(size: 12.5, weight: .semibold))
                                .monospacedDigit()
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(on ? .black : .white.opacity(0.88))
                                .padding(.horizontal, 11)
                                .frame(height: 30)
                                .background(Capsule().fill(on ? (s == 0 ? Color.white : Color.tungsten) : Color.clear))
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(s == 0 ? "Timer off" : "\(s) second timer")
                    }
                }
                .padding(.trailing, 4)
                .background(Capsule().fill(Color.white.opacity(0.08)).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
            }
            .padding(.horizontal, inset)
            .padding(.top, inset)

            Spacer(minLength: 8)

            // Row 1: Exact-fit 4-up Filmstrip rail (or Composition Guides rail when Guides mode is open)
            Group {
                if panel == .guides {
                    VStack(spacing: 8) {
                        CompositionGuideStrip(
                            selected: activeGuide,
                            favourites: favouriteGuideIDs,
                            isProUnlocked: HalviTelemetry.isProUnlocked,
                            onSelect: { selectGuide($0) },
                            onClose: { withAnimation(.snappy(duration: 0.2)) { panel = .tools } }
                        )
                        if let g = activeGuide {
                            CompositionGhostBar(
                                exampleCount: g.exampleResources.count,
                                selectedExample: $ghostExampleIndex,
                                opacity: $ghostOpacity
                            )
                        }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: cardGap) {
                            ForEach(Look.shelf) { look in
                                stockCard(look)
                                    .frame(width: cardW, height: stripH)
                                    .id(look.id)
                            }
                        }
                    }
                    .padding(.horizontal, inset)
                }
            }
            .frame(height: stripH)
            .accessibilityIdentifier("duo stock deck")

            Spacer(minLength: 10)

            // Row 2: Live Tactile Hardware Dial Console (Segmented Focal + Live Optical EV/WB Graduated Ruler + WB Toggle)
            HStack(spacing: 12) {
                HStack(spacing: 3) {
                    ForEach(studio.presets.prefix(3), id: \.self) { f in
                        let on = abs(studio.focal - f) < 0.5
                        Button { studio.focus(f) } label: {
                            Text("\(Framing.mm(f))")
                                .font(.system(size: 13, weight: .semibold))
                                .monospacedDigit()
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(on ? .black : .white.opacity(0.86))
                                .padding(.horizontal, 11)
                                .frame(height: 32)
                                .background(Capsule().fill(on ? Color.white : Color.clear))
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(Framing.mm(f)) mm")
                    }
                }
                .padding(3)
                .background(Capsule().fill(Color.white.opacity(0.08)).strokeBorder(Color.white.opacity(0.11), lineWidth: 0.75))

                // Real tactile graduated optical dial right on the flat tabletop deck (EV default, swaps to WB Kelvin)
                HStack(spacing: 8) {
                    Text(panel == .temperature ? "WB" : "EV")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(panel == .temperature || abs(studio.bias) >= 0.05 ? Color.tungsten : .white.opacity(0.72))
                        .fixedSize(horizontal: true, vertical: false)
                    Group {
                        if panel == .temperature {
                            Temperature(kelvin: $studio.kelvin)
                        } else {
                            Exposure(value: $studio.bias)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.white.opacity(0.055))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75))
                )

                tabletopTogglePill(
                    title: studio.kelvin.map { "\(Int($0))K" } ?? "WB Auto",
                    icon: "thermometer.medium",
                    active: panel == .temperature || studio.kelvin != nil
                ) { toggle(.temperature) }
            }
            .padding(.horizontal, inset)

            Spacer(minLength: 10)
            Divider().overlay(Color.white.opacity(0.08)).padding(.horizontal, inset)
            Spacer(minLength: 10)

            // Row 3: Oversized Commanding Tabletop Shutter Release (98pt brushed metallic disc + 100% symmetrical 2+2 tactile deck)
            HStack(spacing: 12) {
                HStack(spacing: 10) {
                    Button { if !studio.prints.isEmpty { cover = .album } } label: {
                        ZStack {
                            if let p = studio.prints.first {
                                Thumb(print: p, px: Int(60 * scale)).frame(width: 60, height: 60)
                            } else {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Color.white.opacity(0.09))
                                    .overlay(
                                        VStack(spacing: 3) {
                                            Image(systemName: "photo.stack").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.90))
                                            Text("Roll").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.76))
                                        }
                                    )
                                    .frame(width: 60, height: 60)
                            }
                            if studio.developing > 0 { ProgressView().tint(.white) }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Last photo")

                    tabletopIconBtn(systemImage: "photo.badge.plus", label: "Develop again") {
                        cover = .importing
                    }
                    tabletopIconBtn(
                        systemImage: "squareshape.split.3x3",
                        label: "Composition Guides",
                        lit: activeGuide != nil || panel == .guides
                    ) {
                        toggle(.guides)
                    }
                    .accessibilityIdentifier("composition guides toggle")
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                shutterButton(diameter: 98)

                HStack(spacing: 10) {
                    tabletopIconBtn(
                        systemImage: studio.flash ? "bolt.fill" : "bolt.slash",
                        label: "Flash",
                        lit: studio.flash,
                        disabled: !studio.capture.hasFlash && !Capture.simulated
                    ) {
                        studio.flash.toggle()
                    }
                    tabletopIconBtn(
                        systemImage: "arrow.triangle.2.circlepath",
                        label: "Switch camera",
                        disabled: flipping
                    ) {
                        guard !Capture.simulated, !flipping else { return }
                        flipping = true
                        Task { defer { flipping = false }; await studio.flip() }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, inset)
            .padding(.bottom, inset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(red: 0.055, green: 0.055, blue: 0.065))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                )
        )
    }

    private func tabletopTogglePill(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11.5, weight: .semibold))
                Text(title).font(.system(size: 12.5, weight: .semibold)).monospacedDigit().lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(active ? Color.tungsten : .white.opacity(0.86))
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                Capsule()
                    .fill(active ? Color.tungsten.opacity(0.16) : Color.white.opacity(0.08))
                    .overlay(Capsule().strokeBorder(active ? Color.tungsten.opacity(0.55) : Color.white.opacity(0.10), lineWidth: 0.75))
            )
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
    }

    private func tabletopIconBtn(systemImage: String, label: String, lit: Bool = false, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(lit ? Color.tungsten : .white.opacity(disabled ? 0.35 : 0.9))
                .frame(width: 44, height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(0.09), lineWidth: 0.75))
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(label)
    }

    /// Right-hand tactile film stock & shutter console shared cleanly by Open Flat and Book Vertical postures.
    private func duoRightConsole(
        width: CGFloat,
        height: CGFloat,
        topTrailingClearance: CGFloat,
        postureTag: String?,
        showFocalRow: Bool
    ) -> some View {
        let deckW = max(240, width - 20)
        return VStack(spacing: 10) {
            // Top console bar — ONLY this header offsets right for system status pill (`topTrailingClearance`)
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(studio.look.name)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(studio.look.year)
                            .font(.system(size: 13, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.tungsten)
                    }
                    Text(studio.look.vibe)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Button { cover = .cameras(.list) } label: {
                    HStack(spacing: 4) {
                        Text("All 11")
                            .font(.system(size: 12.5, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(.white.opacity(0.88))
                    .padding(.horizontal, 11)
                    .frame(height: 32)
                    .background(Capsule().fill(Color.white.opacity(0.08)).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("All 11 film stocks")
            }
            .padding(.leading, 14)
            .padding(.trailing, max(12, topTrailingClearance))
            .padding(.top, 14)

            // 11-Camera Visual Film Stock Grid — dynamically sized to fit exact complete rows at rest (zero razor-sliced half-row)
            GeometryReader { gridGeo in
                let rows: CGFloat = showFocalRow ? 3 : 4
                let rowGap: CGFloat = 10
                let cardH = max(68, floor((gridGeo.size.height - rowGap * (rows - 1) - 4) / rows))
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: rowGap) {
                        ForEach(Look.shelf) { look in stockCard(look).frame(height: cardH) }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 2)
                }
            }
            .accessibilityIdentifier("duo stock deck")

            if showFocalRow {
                HStack(spacing: 6) {
                    ForEach(studio.presets.prefix(4), id: \.self) { f in
                        let on = abs(studio.focal - f) < 0.5
                        Button { studio.focus(f) } label: {
                            Text("\(Framing.mm(f))mm")
                                .font(.system(size: 12, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(on ? .black : .white.opacity(0.86))
                                .frame(maxWidth: .infinity)
                                .frame(height: 32)
                                .background(Capsule().fill(on ? Color.white : Color.white.opacity(0.10)))
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
            }

            Divider().overlay(Color.white.opacity(0.08))

            toolRow(deckW, duoTactile: true)
                .frame(width: deckW, height: 48)

            bottomRow(deckW, shutterDiameter: 74, monolineRightSymbol: "film.stack", monolineRightLabel: "Stocks")
                .frame(width: deckW, height: 84)
                .padding(.bottom, 10)
        }
        .frame(width: width, height: height)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color(red: 0.055, green: 0.055, blue: 0.065))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                )
        )
    }

    /// Book posture: one row of 4:3 stock cards that keeps the loaded stock centred.
    private var stockStrip: some View {
        GeometryReader { strip in
            let h = min(strip.size.height, 150)
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(Look.shelf) { look in stockCard(look).frame(width: h * 4 / 3, height: h).id(look.id) }
                    }
                    .padding(.horizontal, 14)
                }
                .frame(height: h)
                .frame(maxHeight: .infinity)
                .onAppear { reader.scrollTo(studio.look.id, anchor: .center) }
                .onChange(of: studio.look.id) { _, id in withAnimation(.snappy(duration: 0.3)) { reader.scrollTo(id, anchor: .center) } }
            }
        }
        .accessibilityIdentifier("duo stock deck")
    }

    /// A stock as its sample photo; the loaded one gets an amber border drawn inside its own edge.
    private func stockCard(_ look: Look) -> some View {
        let active = look.id == studio.look.id
        let locked = !HalviTelemetry.isProUnlocked && !look.isFree
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button {
            if locked {
                activeSheet = .paywall(look)
            } else {
                withAnimation(.snappy(duration: 0.2)) { studio.look = look }
            }
        } label: {
            Color(white: 0.14)
                .overlay {
                    let cardFile = Bundle.main.path(forResource: "card-\(look.id)", ofType: "heic")
                        ?? Bundle.main.path(forResource: "\(look.id)-\(look.heroSample)", ofType: "heic")
                    if let img = cardFile.flatMap(UIImage.init(contentsOfFile:)) ?? Onboarding.sampleImage(for: look) {
                        Image(uiImage: img).resizable().scaledToFill()
                    }
                }
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.22),
                            .init(color: .black.opacity(0.62), location: 0.66),
                            .init(color: .black.opacity(0.92), location: 1.0)
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
                .overlay(alignment: .bottomLeading) {
                    Text(look.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.bottom, 8)
                }
                .overlay {
                    if active { shape.strokeBorder(Color.tungsten.opacity(0.5), lineWidth: 6).blur(radius: 5) }
                }
                .overlay { shape.strokeBorder(active ? Color.tungsten : Color.white.opacity(0.14), lineWidth: active ? 2 : 1) }
                .clipShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("duo-stock-\(look.id)")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

extension Color {
    /// Tungsten amber, #FF9E38: the one accent for what is loaded, open or off its default.
    static let tungsten = Color(red: 1, green: 0.62, blue: 0.22)
}

/// A stock by its name and model year, as the viewfinder and Look Studio head themselves.
struct StockTag: View {
    let look: Look
    @ScaledMetric(relativeTo: .caption) private var scaledSize: CGFloat = 12.0

    init(look: Look, size: Double = 12.0) {
        self.look = look
        _scaledSize = ScaledMetric(wrappedValue: CGFloat(size), relativeTo: .caption)
    }

    var body: some View {
        let clamped = min(scaledSize, 20)
        HStack(spacing: 5) {
            Text(look.name).font(.system(size: clamped, weight: .semibold)).foregroundStyle(.white)
            Text("·").foregroundStyle(.white.opacity(0.75))
            Text(look.year).font(.system(size: max(11, clamped - 1), weight: .semibold)).monospacedDigit().foregroundStyle(Color.tungsten)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }
}

nonisolated struct Thirds: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for i in 1...2 {
            let x = r.minX + r.width * Double(i) / 3, y = r.minY + r.height * Double(i) / 3
            p.move(to: CGPoint(x: x, y: r.minY)); p.addLine(to: CGPoint(x: x, y: r.maxY))
            p.move(to: CGPoint(x: r.minX, y: y)); p.addLine(to: CGPoint(x: r.maxX, y: y))
        }
        return p
    }
}

struct Exposure: View {
    @Binding var value: Double

    static func text(_ v: Double) -> String { abs(v) < 0.05 ? "0" : String(format: "%+.1f", v) }

    var body: some View {
        HStack(spacing: 10) {
            Button { value = 0 } label: {
                Image(systemName: "arrow.counterclockwise").font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(Circle().fill(Color.white.opacity(0.14)))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Reset exposure")
            Ruler(value: $value, range: -2...2, step: 0.1, label: Exposure.text(value))
                .frame(width: 230, height: 44)
                .accessibilityIdentifier("exposure ruler")
        }
    }
}

struct Temperature: View {
    @Binding var kelvin: Double?

    static func colour(_ k: Double) -> Color {
        let t = (k - 2500) / 6500
        return Color(red: 0.35 + 0.6 * t, green: 0.55 + 0.1 * (1 - abs(t - 0.5) * 2), blue: 0.95 - 0.6 * t)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button { kelvin = nil } label: {
                Text("A").font(.system(size: 15, weight: .semibold)).foregroundStyle(kelvin == nil ? .black : .white)
                    .frame(width: 36, height: 36).background(Circle().fill(kelvin == nil ? Color.white : Color.white.opacity(0.14)))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Automatic white balance")
            .accessibilityAddTraits(kelvin == nil ? .isSelected : [])
            Ruler(value: Binding(get: { kelvin ?? 5500 }, set: { kelvin = $0 }), range: 2500...9000, step: 100,
                  label: kelvin.map { "\(Int($0))K" } ?? "Auto",
                  track: LinearGradient(colors: [Temperature.colour(2500), Color(white: 0.85), Temperature.colour(9000)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 230, height: 44)
                .accessibilityIdentifier("temperature ruler")
        }
    }
}

struct Ruler: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let label: String
    var track: LinearGradient? = nil
    @State private var from: Double?

    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let t = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                if let track {
                    Capsule().fill(track).frame(height: 6).frame(maxHeight: .infinity, alignment: .center).offset(y: 6)
                } else {
                    HStack(spacing: 0) {
                        ForEach(0..<21) { i in
                            Rectangle().fill(.white.opacity(i % 5 == 0 ? 0.8 : 0.35)).frame(width: 1, height: i % 5 == 0 ? 12 : 7)
                            if i < 20 { Spacer(minLength: 0) }
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .center).offset(y: 6)
                }
                Capsule().fill(.white).frame(width: 3, height: 18).offset(x: t * w - 1.5, y: 6)
                Text(label).font(.system(size: 12.5, weight: .bold)).monospacedDigit().foregroundStyle(.white)
                    .fixedSize().frame(width: 60).offset(x: t * w - 30, y: -12)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let start = from ?? value
                from = start
                let raw = start + v.translation.width / w * (range.upperBound - range.lowerBound)
                value = min(max((raw / step).rounded() * step, range.lowerBound), range.upperBound)
            }.onEnded { _ in from = nil })
        }
        .accessibilityElement()
        .accessibilityValue(label)
        .accessibilityAdjustableAction { d in
            value = min(max(value + (d == .increment ? step : -step), range.lowerBound), range.upperBound)
        }
    }
}

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.92 : 1).animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    var value: String? = nil
    var tint: Color = .white
    var background = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: background ? 52 : 44, height: background ? 52 : 44)
                .background(Circle().fill(Color.white.opacity(background ? 0.12 : 0)))
        }
        .accessibilityLabel(label)
        .accessibilityValue(value ?? "")
    }
}

enum Symbol {
    static func image(_ name: String, on: Bool) -> Image {
        guard let base = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)) else { return Image(systemName: name) }
        if on { return Image(uiImage: base) }
        let s = base.size
        let slashed = UIGraphicsImageRenderer(size: s).image { ctx in
            base.withTintColor(.black).draw(in: CGRect(origin: .zero, size: s))
            let c = ctx.cgContext
            c.setLineCap(.round)
            c.move(to: CGPoint(x: s.width * 0.1, y: s.height * 0.1)); c.addLine(to: CGPoint(x: s.width * 0.9, y: s.height * 0.9))
            c.setBlendMode(.clear); c.setLineWidth(4); c.strokePath()
            c.move(to: CGPoint(x: s.width * 0.1, y: s.height * 0.1)); c.addLine(to: CGPoint(x: s.width * 0.9, y: s.height * 0.9))
            c.setBlendMode(.normal); c.setStrokeColor(UIColor.black.cgColor); c.setLineWidth(1.5); c.strokePath()
        }
        return Image(uiImage: slashed.withRenderingMode(.alwaysTemplate))
    }
}

struct CameraStrip: View {
    @Binding var selected: Look
    var favourites: Set<String> = []
    var idPrefix = "camera-"
    @State private var middle: String?

    static let step = 88.0

    var body: some View {
        GeometryReader { g in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Look.shelf) { look in
                        let on = look.id == selected.id
                        let starred = favourites.contains(look.id)
                        Button { withAnimation(.snappy) { middle = look.id } } label: {
                            VStack(spacing: 4) {
                                ZStack(alignment: .topTrailing) {
                                    CameraBody(kind: look.kind).frame(width: 36, height: 26)
                                        .opacity(on ? 1 : 0.82)
                                    if starred {
                                        Circle().fill(Color(red: 1, green: 0.82, blue: 0.25))
                                            .frame(width: 5, height: 5)
                                            .offset(x: 4, y: -1)
                                    }
                                }
                                Text(look.name).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                                    .foregroundStyle(on ? .black : .white.opacity(0.82))
                                    .padding(.horizontal, 6).frame(height: 18)
                                    .background(Capsule().fill(on ? Color.white : .clear))
                            }
                            .frame(width: CameraStrip.step, height: 56)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .id(look.id)
                        .accessibilityLabel(look.name)
                        .accessibilityIdentifier("\(idPrefix)\(look.id)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, (g.size.width - CameraStrip.step) / 2, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $middle, anchor: .center)
            .mask {
                // Smooth outer-edge fade so off-center labels feather cleanly to transparent instead of clipping.
                let fade = min(0.36, max(0.24, (CameraStrip.step * 1.25) / max(g.size.width, 1)))
                LinearGradient(stops: [.init(color: .clear, location: 0),
                                       .init(color: .clear, location: 0.08),
                                       .init(color: .black, location: fade),
                                       .init(color: .black, location: 1 - fade),
                                       .init(color: .clear, location: 0.92),
                                       .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .accessibilityIdentifier("camera strip")
        }
        .onAppear { middle = selected.id }
        .onChange(of: middle) { _, id in
            if let look = Look.shelf.first(where: { $0.id == id }), look != selected {
                selected = look
                // If selection was gated (e.g. locked Pro stock), snap scroll position back to the active stock
                // so the strip stays visually synced and tapping the Pro stock again re-triggers the paywall.
                if selected.id != id {
                    withAnimation(.snappy) { middle = selected.id }
                }
            }
        }
        .onChange(of: selected) { _, look in if middle != look.id { withAnimation(.snappy) { middle = look.id } } }
    }
}
