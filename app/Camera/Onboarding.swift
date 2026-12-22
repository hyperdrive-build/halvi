import AVFoundation
import MoneyKit
import SwiftUI

/// Optional film tour and contextual Pro offer. Normal launches go straight to the camera.
struct Onboarding: View {
    static var resetByLaunch: Bool { ProcessInfo.processInfo.arguments.contains("-resetOnboarding") }

    /// Five signature stocks rendered on matching Retina photography so turning the dial transforms the frame live.
    static let featured: [Look] = ["compact", "square", "cine", "halfframe", "mono"].map(Look.named)

    enum PlanChoice: String, Equatable {
        case annual
        case lifetime
    }

    let paywallLook: Look?
    let onFinish: (_ selected: Look, _ requestCamera: Bool) -> Void

    init(paywallLook: Look? = nil, onFinish: @escaping (_ selected: Look, _ requestCamera: Bool) -> Void) {
        self.paywallLook = paywallLook
        self.onFinish = onFinish
        _beat = State(initialValue: paywallLook == nil ? 0 : 2)
    }

    private var paywallOnly: Bool { paywallLook != nil }

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var heroNS

    @State private var beat: Int
    @State private var stockIndex = {
        if let id = UserDefaults.standard.string(forKey: "onboardingStock"),
           let idx = Onboarding.featured.firstIndex(where: { $0.id == id }) { return idx }
        return 0
    }()
    @State private var dialOffset = 0.0
    @State private var fineTick = 0
    @State private var splitRatio = 0.52
    @State private var splitDetentTick = 0
    @State private var lastSplitSide = 1
    @State private var selectedPlan: PlanChoice = .annual
    @State private var didApplyDefaultPlan = false
    @State private var planTick = 0
    @State private var paywallNotice: String?
    @State private var paywallViewed = false
    @State private var asking = false
    @State private var activeExitOfferPlan: PaywallPlan?
    @State private var didShowExitOffer = false

    private static let amber = Color(red: 1.0, green: 0.62, blue: 0.22)
    private static let selectedCardFill = Color(white: 0.12)
    private static let cardFill = Color(white: 0.067)
    private var activeLook: Look { paywallLook ?? Onboarding.featured[stockIndex] }
    /// When finishing without Halvi Pro, hand off an honestly free stock rather than silently unlocking a Pro camera.
    private var handoffLook: Look {
        (activeLook.isFree || HalviTelemetry.isProUnlocked) ? activeLook : Look.named("compact")
    }
    private var store: MoneyStore { HalviTelemetry.store }

    private var annualPlan: PaywallPlan? { store.plan(for: .annual) }
    private var lifetimePlan: PaywallPlan? { store.plan(for: .lifetime) }

    private var trialDays: Int? {
        guard let plan = annualPlan, plan.hasFreeTrial else { return nil }
        return plan.introTrialDays
    }

    private var annualPriceText: String { annualPlan?.displayPrice ?? "—" }
    private var annualPerMonthText: String {
        guard let raw = annualPlan?.perMonthPrice, !raw.isEmpty else { return "" }
        return raw.contains("/") ? raw : "\(raw)/mo"
    }
    private var lifetimePriceText: String { lifetimePlan?.displayPrice ?? "—" }
    private var annualAvailable: Bool { annualPlan != nil }
    private var lifetimeAvailable: Bool { lifetimePlan != nil }
    private var stockLabel: String { "\(activeLook.name) \(activeLook.year)" }

    var body: some View {
        GeometryReader { safe in
            GeometryReader { g in
                let w = min(g.size.width, 520)
                let h = g.size.height
                let compact = h < 700
                let hwSafe = Studio.hardwareSafeArea
                let topPad = max(safe.safeAreaInsets.top, hwSafe.top, compact ? 12 : 54)
                let bottomPad = max(safe.safeAreaInsets.bottom, hwSafe.bottom, compact ? 10 : 22)
                let footerH: Double = compact ? 114 : 124
                let stageH = max(300, h - topPad - bottomPad - 44 - footerH)

                ZStack {
                    Color.black.ignoresSafeArea()

                    VStack(spacing: 0) {
                        topBar
                            .padding(.horizontal, 16)
                            .padding(.top, topPad)

                        ZStack {
                            switch beat {
                            case 0:
                                beatOneStage(width: w, height: stageH, compact: compact)
                                    .transition(stageTransition)
                            case 1:
                                beatTwoStage(width: w, height: stageH, compact: compact)
                                    .transition(stageTransition)
                            case 2:
                                ScrollView {
                                    beatThreePaywallStage(width: w, height: stageH, compact: compact)
                                        .frame(minHeight: stageH)
                                }
                                .scrollBounceBehavior(.basedOnSize)
                                .transition(stageTransition)
                            default:
                                beatFourViewfinderStage(width: w, height: stageH, compact: compact)
                                    .transition(stageTransition)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        anchoredFooter(compact: compact, bottomPad: bottomPad)
                    }
                    .frame(maxWidth: 520, maxHeight: .infinity)

                    if let offerPlan = activeExitOfferPlan {
                        MoneyDismissExitOfferOverlay(
                            store: store,
                            offerPlan: offerPlan,
                            placement: paywallOnly ? "camera_gate_paywall" : "onboarding_paywall"
                        ) {
                            activeExitOfferPlan = nil
                            completePaywallDismiss()
                        }
                        .transition(.opacity)
                        .zIndex(50)
                    }
                }
                .frame(width: g.size.width, height: g.size.height)
            }
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
        .sensoryFeedback(.selection, trigger: fineTick)
        .sensoryFeedback(.impact(flexibility: .solid, intensity: 0.72), trigger: stockIndex)
        .sensoryFeedback(.selection, trigger: splitDetentTick)
        .sensoryFeedback(.selection, trigger: planTick)
        .task {
            if paywallOnly {
                if !paywallViewed {
                    paywallViewed = true
                    store.recordPaywallViewed(placement: "camera_gate_paywall")
                }
            } else {
                recordBeatViewed(beat)
            }
            await store.loadProducts()
            if !didApplyDefaultPlan, !store.plans.isEmpty {
                didApplyDefaultPlan = true
                if store.isLifetimeBetterValueThanAnnual {
                    selectedPlan = .lifetime
                }
            }
        }
        .onChange(of: beat) { _, next in
            if !paywallOnly {
                recordBeatViewed(next)
            }
            if next == 2, !paywallViewed {
                paywallViewed = true
                store.recordPaywallViewed(placement: "onboarding_paywall")
            }
        }
        .onChange(of: store.isPro) { _, unlocked in
            if unlocked, activeExitOfferPlan != nil {
                activeExitOfferPlan = nil
                if paywallOnly { onFinish(activeLook, false) } else { transitionTo(3) }
            }
        }
    }

    private var stageTransition: AnyTransition {
        reduceMotion ? .opacity : .moneyDepthBlur
    }

    private func beatID(for step: Int) -> String {
        switch step {
        case 0: return "film_dial"
        case 1: return "split_compare"
        case 2: return "paywall"
        default: return "camera_permission"
        }
    }

    private func recordBeatViewed(_ step: Int) {
        MoneyFunnel.shared.recordOnboardingBeatViewed(
            appID: HalviTelemetry.config.appID,
            stepIndex: step,
            stepID: beatID(for: step),
            flowVersion: "v1"
        )
    }

    private func transitionTo(_ nextBeat: Int) {
        if reduceMotion {
            beat = nextBeat
        } else {
            withAnimation(MoneyOnboardingSpring.heroMorph) { beat = nextBeat }
        }
    }

    // MARK: - Top Bar with 4-Segment Elongating Progress Track

    private var topBar: some View {
        HStack {
            ZStack {
                if beat > 0 && !paywallOnly {
                    Button {
                        paywallNotice = nil
                        transitionTo(beat == 3 && (activeLook.isFree || store.isPro) ? 1 : beat - 1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.78))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(asking || store.purchaseState.isBusy)
                    .accessibilityLabel(String(localized: "Back"))
                    .accessibilityIdentifier("onboarding back")
                    .transition(stageTransition)
                }
            }
            .frame(width: 44, height: 44)

            Spacer()

            if !paywallOnly {
                MoneyOnboardingProgressBar(
                    totalSteps: 4,
                    currentStep: beat,
                    activeColor: Self.amber,
                    inactiveColor: .white.opacity(0.22)
                )
            }

            Spacer()

            ZStack {
                if beat == 0 || beat == 1 {
                    Button {
                        if !paywallOnly {
                            MoneyFunnel.shared.recordOnboardingBeatSkipped(
                                appID: HalviTelemetry.config.appID,
                                stepIndex: beat,
                                stepID: beatID(for: beat),
                                flowVersion: "v1"
                            )
                            MoneyFunnel.shared.recordOnboardingCompleted(
                                appID: HalviTelemetry.config.appID,
                                flowVersion: "v1",
                                intent: handoffLook.id
                            )
                        }
                        onFinish(handoffLook, false)
                    } label: {
                        Text("Skip")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .frame(minWidth: 44, minHeight: 44)
                            .padding(.horizontal, 4)
                            .contentShape(Rectangle())
                    }
                    .disabled(asking)
                    .accessibilityIdentifier("onboarding skip")
                    .transition(stageTransition)
                } else if beat == 2 && activeExitOfferPlan == nil {
                    Button {
                        handlePaywallCloseTap()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.66))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(store.purchaseState.isBusy)
                    .accessibilityLabel(String(localized: "Close"))
                    .accessibilityIdentifier("onboarding paywall close")
                    .transition(stageTransition)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
        }
        .frame(height: 44)
    }

    // MARK: - Beat 1: Darkroom Viewfinder Preview + Tactile Camera Stock Dial

    private func beatOneStage(width w: Double, height h: Double, compact: Bool) -> some View {
        let heroW = w - 32
        let heroH = min(heroW * 1.0, h * (compact ? 0.52 : 0.58))
        return VStack(spacing: 0) {
            Spacer(minLength: compact ? 4 : 8)

            ZStack {
                ZStack {
                    if let img = Onboarding.sampleImage(for: activeLook) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: heroW, height: heroH)
                            .clipped()
                            .id(activeLook.id)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.22), value: activeLook.id)

                VStack {
                    HStack(spacing: 5) {
                        Text(activeLook.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.white)
                        Text("·")
                            .foregroundStyle(.white.opacity(0.45))
                        Text(activeLook.vibe)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                    }
                    .lineLimit(1)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Capsule().fill(Color.black.opacity(0.76)).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.6))
                    .padding(.top, 12)

                    Spacer()

                }
                .transaction { $0.animation = nil }
            }
            .frame(width: heroW, height: heroH)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.11), lineWidth: 0.7))
            .matchedGeometryEffect(id: "heroFilmFrame", in: heroNS)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(activeLook.name), \(activeLook.vibe)")
            .accessibilityIdentifier("onboarding preview")

            FilmDial(
                stocks: Onboarding.featured,
                index: $stockIndex,
                offset: $dialOffset,
                fineTick: $fineTick
            )
            .frame(width: heroW, height: 116)
            .padding(.top, compact ? 10 : 14)
            .moneyStaggeredEntrance(index: 1, baseDelay: 0.05)

            Spacer(minLength: compact ? 6 : 10)

            VStack(spacing: compact ? 4 : 6) {
                MoneyBlurTextReveal(
                    String(localized: "Find your film look"),
                    italicWord: String(localized: "film"),
                    font: .system(size: compact ? 23 : 27, weight: .bold),
                    italicFont: .system(size: compact ? 25 : 29, weight: .medium, design: .serif).italic(),
                    color: .white,
                    baseDelay: 0.04,
                    wordDelay: 0.035
                )
                Text("Turn the dial to try each camera.")
                    .font(.system(size: compact ? 13.5 : 14.5, weight: .regular))
                    .foregroundStyle(.white.opacity(0.62))
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .moneyStaggeredEntrance(index: 2, baseDelay: 0.09)
            }
            .padding(.horizontal, 24)

            Spacer(minLength: compact ? 6 : 10)
        }
    }

    // MARK: - Beat 2: Live Split-Compare Film Proof

    private func beatTwoStage(width w: Double, height h: Double, compact: Bool) -> some View {
        let heroW = w - 32
        let heroH = min(heroW * 1.0, h * (compact ? 0.54 : 0.60))
        let traits = Onboarding.stockTraits(for: activeLook)

        return VStack(spacing: 0) {
            Spacer(minLength: compact ? 4 : 8)

            ZStack {
                if let filmImg = Onboarding.splitFilmImage(for: activeLook) {
                    Image(uiImage: filmImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: heroW, height: heroH)
                        .clipped()
                }
                if let origImg = Onboarding.splitOriginalImage(for: activeLook) {
                    Image(uiImage: origImg)
                        .resizable()
                        .scaledToFill()
                        .frame(width: heroW, height: heroH)
                        .clipped()
                        .mask(alignment: .leading) {
                            Rectangle().frame(width: heroW * splitRatio, height: heroH)
                        }
                }

                // Crisp amber hairline + centered capsule grip matching LookStudio.swift
                let lineX = heroW * splitRatio
                Rectangle()
                    .fill(Self.amber)
                    .frame(width: 1.5, height: heroH)
                    .position(x: lineX, y: heroH / 2)
                Capsule()
                    .fill(Self.amber)
                    .frame(width: 6, height: 34)
                    .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    .position(x: lineX, y: heroH / 2)

                // Top-left Original / Top-right Stock Name pills
                VStack {
                    HStack {
                        Text("Original")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.94))
                            .padding(.horizontal, 11)
                            .frame(height: 28)
                            .background(Capsule().fill(Color.black.opacity(0.62)))
                            .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.6))
                        Spacer()
                        Text(stockLabel)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.94))
                            .padding(.horizontal, 11)
                            .frame(height: 28)
                            .background(Capsule().fill(Color.black.opacity(0.62)))
                            .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.6))
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    Spacer()
                }
            }
            .frame(width: heroW, height: heroH)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let next = min(max(value.location.x / max(heroW, 1), 0.08), 0.92)
                        splitRatio = next
                        let side = next < 0.49 ? -1 : (next > 0.51 ? 1 : 0)
                        if side != lastSplitSide, side == 0 {
                            splitDetentTick += 1
                        }
                        lastSplitSide = side
                    }
            )
            .matchedGeometryEffect(id: "heroFilmFrame", in: heroNS)
            .accessibilityElement()
            .accessibilityLabel("Original versus \(stockLabel) split comparison")
            .accessibilityValue("\(Int((splitRatio * 100).rounded())) percent")
            .accessibilityIdentifier("onboarding split compare")
            .accessibilityAdjustableAction { dir in
                splitRatio = min(max(splitRatio + (dir == .increment ? 0.12 : -0.12), 0.10), 0.90)
            }

            // Three hairline optical readout chips spanning the frame width
            HStack(spacing: 6) {
                ForEach(traits, id: \.self) { trait in
                    Text(trait)
                        .font(.system(size: compact ? 11 : 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.76))
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 6)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Self.cardFill))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.white.opacity(0.11), lineWidth: 0.6))
                }
            }
            .frame(width: heroW)
            .padding(.top, compact ? 10 : 12)
            .moneyStaggeredEntrance(index: 1, baseDelay: 0.05)

            Spacer(minLength: compact ? 8 : 14)

            VStack(spacing: compact ? 4 : 6) {
                emphasizedHeadline(
                    prefix: String(localized: "Try "),
                    italic: stockLabel,
                    suffix: "",
                    compact: compact
                )
                Text("Drag to compare with the original.")
                    .font(.system(size: compact ? 13 : 14.5, weight: .regular))
                    .foregroundStyle(.white.opacity(0.62))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .moneyStaggeredEntrance(index: 2, baseDelay: 0.09)
            }
            .padding(.horizontal, 20)

            Spacer(minLength: compact ? 6 : 12)
        }
    }

    // MARK: - Beat 3: Personalized Paywall Bridge

    private func beatThreePaywallStage(width w: Double, height h: Double, compact: Bool) -> some View {
        let contentW = w - 32
        let bannerH: Double = compact ? 50 : min(110, h * 0.18)

        return ScrollView(.vertical, showsIndicators: false) {
        VStack(spacing: 0) {
            Spacer(minLength: compact ? 2 : 8)

            // Compact darkroom film-card hero echoing the user's chosen stock & studio camera
            if !compact {
            ZStack {
                if let img = Onboarding.splitFilmImage(for: activeLook) ?? Onboarding.sampleImage(for: activeLook) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: contentW, height: bannerH, alignment: .top)
                        .clipped()
                }
                LinearGradient(
                    colors: [Color.black.opacity(0.12), Color.black.opacity(0.68)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack {
                    Spacer()
                    HStack(alignment: .bottom) {
                        HStack(spacing: 6) {
                            Text(stockLabel)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 11)
                        .frame(height: 28)
                        .background(Capsule().fill(Color.black.opacity(0.68)))
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.6))

                        Spacer()

                        CameraBody(kind: activeLook.kind)
                            .frame(width: 44, height: 30)
                            .frame(width: 54, height: 38)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(white: 0.16).opacity(0.92)))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.white.opacity(0.28), lineWidth: 0.75))
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                }
            }
            .frame(width: contentW, height: bannerH)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
            .matchedGeometryEffect(id: "heroFilmFrame", in: heroNS)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(stockLabel) selected")
            }

            Spacer(minLength: compact ? 6 : 18)

            VStack(spacing: 5) {
                emphasizedHeadline(
                    prefix: String(localized: "Shoot with "),
                    italic: String(localized: "three more cameras"),
                    suffix: "",
                    compact: compact
                )
                Text("Pro adds Cine, Square 120 and Toy, four guides, fine adjustments and batch saves.")
                    .font(.system(size: compact ? 13 : 15))
                    .foregroundStyle(.white.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Eight cameras stay free.")
                    .font(.system(size: compact ? 13 : 15, weight: .medium))
                    .foregroundStyle(.white)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)

            Spacer(minLength: compact ? 10 : 18)

            // Only show trial terms for eligible App Store accounts.
            ZStack {
                if selectedPlan == .annual, let trialDays {
                    MoneyTrialTimelineCard(
                        store: store,
                        plan: annualPlan,
                        trialDays: trialDays,
                        billingPrice: annualAvailable ? "\(annualPriceText)/yr" : nil,
                        showsHeader: false,
                        compact: compact,
                        alwaysShow: false
                    )
                    .transition(.opacity)
                } else {
                    planBenefits(compact: compact)
                        .transition(.opacity)
                }
            }
            .frame(width: contentW, alignment: .leading)
            .animation(.easeOut(duration: 0.2), value: selectedPlan)

            Spacer(minLength: compact ? 12 : 18)

            // Keep MoneyKit’s plan order.
            VStack(spacing: compact ? 8 : 10) {
                let lifetimeFirst = store.isLifetimeBetterValueThanAnnual
                if lifetimeFirst {
                    planCard(
                        choice: .lifetime,
                        title: String(localized: "Lifetime"),
                        subtitle: String(localized: "Pay once"),
                        price: lifetimePriceText,
                        detail: lifetimeAvailable ? String(localized: "Keep forever") : String(localized: "Loading…"),
                        compact: compact,
                        identifier: "onboarding plan lifetime"
                    )
                }
                planCard(
                    choice: .annual,
                    title: String(localized: "Annual"),
                    subtitle: trialDays.map { String(localized: "\($0)-day free trial") } ?? String(localized: "Billed yearly"),
                    price: annualAvailable ? "\(annualPriceText)/yr" : "—",
                    detail: annualAvailable ? annualPerMonthText : String(localized: "Loading…"),
                    compact: compact,
                    identifier: "onboarding plan annual"
                )
                if !lifetimeFirst {
                    planCard(
                        choice: .lifetime,
                        title: String(localized: "Lifetime"),
                        subtitle: String(localized: "Pay once"),
                        price: lifetimePriceText,
                        detail: lifetimeAvailable ? String(localized: "Keep forever") : String(localized: "Loading…"),
                        compact: compact,
                        identifier: "onboarding plan lifetime"
                    )
                }
            }
            .frame(width: contentW)

            if let notice = paywallNotice ?? store.restoreNotice {
                Text(notice)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Self.amber)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.top, 6)
            }

            Spacer(minLength: compact ? 6 : 10)
        }
        .frame(maxWidth: .infinity)
        }
    }

    private func handlePaywallCloseTap() {
        let selectedTier: PlanTier = selectedPlan == .annual ? .annual : .lifetime
        let candidate = MoneyDismissExitOffer.resolvePlan(
            exitOfferPlan: store.exitOfferPlan,
            selectedTier: selectedTier,
            plans: store.plans
        )
        if MoneyDismissExitOffer.shouldOffer(
            enabled: store.effectiveEnableDismissExitOffer,
            isPro: HalviTelemetry.isProUnlocked,
            didOffer: didShowExitOffer,
            offerPlan: candidate
        ), let offer = candidate {
            didShowExitOffer = true
            withAnimation(.easeOut(duration: 0.2)) {
                activeExitOfferPlan = offer
            }
            return
        }
        completePaywallDismiss()
    }

    private func completePaywallDismiss() {
        store.recordPaywallDismissed(placement: paywallOnly ? "camera_gate_paywall" : "onboarding_paywall")
        if paywallOnly {
            onFinish(handoffLook, false)
        } else {
            transitionTo(3)
        }
    }

    private func planBenefits(compact: Bool) -> some View {
        let billing: String = switch selectedPlan {
        case .annual: annualAvailable ? String(localized: "Renews at \(annualPriceText) per year") : String(localized: "Renews annually")
        case .lifetime: lifetimeAvailable ? String(localized: "Pay \(lifetimePriceText) once") : String(localized: "One-time purchase")
        }
        let rows = [
            String(localized: "Adjust exposure, warmth and film strength"),
            String(localized: "Save several photos at once"),
            billing,
        ]
        return VStack(alignment: .leading, spacing: compact ? 10 : 14) {
            ForEach(rows, id: \.self) { text in
                HStack(spacing: 12) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Self.amber)
                        .frame(width: 14)
                    Text(text)
                        .font(.system(size: compact ? 13 : 14, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.84))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                }
            }
        }
        .padding(.horizontal, 4)
    }

    private func planCard(
        choice: PlanChoice,
        title: String,
        subtitle: String,
        price: String,
        detail: String,
        compact: Bool,
        identifier: String
    ) -> some View {
        let active = selectedPlan == choice
        return Button {
            if selectedPlan != choice {
                selectedPlan = choice
                planTick += 1
                paywallNotice = nil
            }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(active ? Self.amber : Color.white.opacity(0.32), lineWidth: 1.8)
                        .frame(width: 22, height: 22)
                    if active {
                        Circle()
                            .fill(Self.amber)
                            .frame(width: 11, height: 11)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: compact ? 15 : 16, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(.system(size: compact ? 12 : 12.5, weight: .regular))
                        .foregroundStyle(.white.opacity(0.58))
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(price)
                        .font(.system(size: compact ? 15 : 16, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text(detail)
                        .font(.system(size: compact ? 11.5 : 12, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.54))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: compact ? 58 : 66)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(active ? Self.selectedCardFill : Self.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(active ? Self.amber : Color.white.opacity(0.14), lineWidth: active ? 1.5 : 0.8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    // MARK: - Beat 4: Post-Paywall Primed Darkroom Viewfinder

    private func beatFourViewfinderStage(width w: Double, height h: Double, compact: Bool) -> some View {
        let readyLook = handoffLook
        let readyLabel = "\(readyLook.name) \(readyLook.year)"
        let frameW = w - 32
        let frameH = min(frameW * 1.06, h * (compact ? 0.56 : 0.62))
        return VStack(spacing: 0) {
            Spacer(minLength: compact ? 6 : 12)

            ZStack {
                if let img = Onboarding.sampleImage(for: readyLook) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: frameW, height: frameH)
                        .clipped()
                        .overlay(Color.black.opacity(0.22))
                }

                ViewfinderCorners(inset: 22, leg: 20)
                    .stroke(Color.white.opacity(0.78), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))

                Circle()
                    .stroke(Color.white.opacity(0.45), lineWidth: 1)
                    .frame(width: 28, height: 28)

            }
            .frame(width: frameW, height: frameH)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 0.75))
            .matchedGeometryEffect(id: "heroFilmFrame", in: heroNS)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(readyLabel) camera ready")

            Spacer(minLength: compact ? 10 : 18)

            VStack(spacing: compact ? 5 : 7) {
                emphasizedHeadline(prefix: "", italic: readyLabel, suffix: String(localized: " is ready."), compact: compact)
                Text("Use the shutter to take a photo.")
                    .font(.system(size: compact ? 13.5 : 14.5, weight: .regular))
                    .foregroundStyle(.white.opacity(0.64))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .moneyStaggeredEntrance(index: 2, baseDelay: 0.09)
            }
            .padding(.horizontal, 24)

            Spacer(minLength: compact ? 8 : 14)
        }
    }

    // MARK: - Editorial Serif Emphasis Headline

    private func emphasizedHeadline(prefix: String, italic: String, suffix: String, compact: Bool) -> some View {
        let baseFont = Font.system(size: compact ? 23 : 27, weight: .bold)
        let serifFont = Font.system(size: compact ? 25 : 29, weight: .medium, design: .serif).italic()
        return (Text(prefix).font(baseFont) + Text(italic).font(serifFont) + Text(suffix).font(baseFont))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.82)
    }

    // MARK: - Rock-Solid Anchored Morphing CTA Footer

    private func anchoredFooter(compact: Bool, bottomPad: Double) -> some View {
        let ctaLabel: String = switch beat {
        case 0: String(localized: "Compare with Original")
        case 1: activeLook.isFree || store.isPro ? String(localized: "Use \(stockLabel)") : String(localized: "See Pro Plans")
        case 2:
            if store.purchaseState.isBusy {
                String(localized: "Connecting…")
            } else if selectedPlan == .annual, let trialDays {
                String(localized: "Start \(trialDays)-Day Free Trial")
            } else if selectedPlan == .annual {
                annualAvailable ? String(localized: "Subscribe for \(annualPriceText)/yr") : String(localized: "Check annual price")
            } else if lifetimeAvailable {
                String(localized: "Unlock Lifetime · \(lifetimePriceText)")
            } else {
                String(localized: "Check lifetime price")
            }
        default: String(localized: "Open Camera")
        }

        let ctaIcon: String? = switch beat {
        case 0: "chevron.right"
        case 3: "camera"
        default: nil
        }

        let ctaIdentifier: String = switch beat {
        case 0: "onboarding next"
        case 1: "onboarding keep stock"
        case 2: "onboarding paywall cta"
        default: "onboarding open camera"
        }

        return VStack(spacing: compact ? 4 : 6) {
            MoneyAnchoredOnboardingCTA(
                ctaLabel,
                trailingSystemImage: ctaIcon,
                foreground: .black,
                background: .white,
                isEnabled: !asking && !store.purchaseState.isBusy
            ) {
                handlePrimaryCTA()
            }
            .accessibilityIdentifier(ctaIdentifier)

            ZStack {
                switch beat {
                case 0:
                    Text("Eight cameras are free.")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.56))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .transition(stageTransition)
                case 1:
                    Text("You can undo the look in Photos.")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.56))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .transition(stageTransition)
                case 2:
                    HStack(spacing: compact ? 8 : 20) {
                        footerLink("Restore", identifier: "onboarding restore") {
                            Task {
                                paywallNotice = nil
                                let restored = await store.restore()
                                if restored {
                                    if paywallOnly { onFinish(activeLook, false) } else { transitionTo(3) }
                                }
                            }
                        }
                        footerLink("Continue free", identifier: "onboarding continue free") {
                            store.recordPaywallDismissed(placement: paywallOnly ? "camera_gate_paywall" : "onboarding_paywall")
                            if paywallOnly {
                                onFinish(handoffLook, false)
                            } else {
                                transitionTo(3)
                            }
                        }
                        footerLink("Terms", identifier: "onboarding terms") {
                            openURL(HalviTelemetry.termsURL)
                        }
                        footerLink("Privacy", identifier: "onboarding privacy") {
                            openURL(HalviTelemetry.privacyURL)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .transition(stageTransition)
                default:
                    Button {
                        if !paywallOnly {
                            MoneyFunnel.shared.recordOnboardingCompleted(
                                appID: HalviTelemetry.config.appID,
                                flowVersion: "v1",
                                intent: handoffLook.id
                            )
                        }
                        onFinish(handoffLook, false)
                    } label: {
                        Text("Not now")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(asking)
                    .accessibilityIdentifier("onboarding not now")
                    .transition(stageTransition)
                }
            }
            .frame(height: 44)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, bottomPad)
    }

    private func footerLink(_ title: LocalizedStringKey, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.68)
                .foregroundStyle(.white.opacity(0.54))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(store.purchaseState.isBusy)
        .accessibilityIdentifier(identifier)
    }

    private func handlePrimaryCTA() {
        switch beat {
        case 0:
            transitionTo(1)
        case 1:
            if activeLook.isFree || store.isPro {
                transitionTo(3)
            } else {
                transitionTo(2)
            }
        case 2:
            Task {
                paywallNotice = nil
                let tier: PlanTier = selectedPlan == .annual ? .annual : .lifetime
                guard let plan = store.plan(for: tier) else {
                    await store.loadProducts()
                    if store.plan(for: tier) == nil {
                        paywallNotice = String(localized: "Price unavailable. You can still use the free cameras.")
                    }
                    return
                }
                let bought = await store.purchase(plan, placement: paywallOnly ? "camera_gate_paywall" : "onboarding_paywall")
                if bought {
                    if paywallOnly { onFinish(activeLook, false) } else { transitionTo(3) }
                } else if case .failed(let msg) = store.purchaseState {
                    paywallNotice = msg
                }
            }
        default:
            guard !asking else { return }
            asking = true
            Task {
                if !Capture.simulated {
                    let wasUndetermined = AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined
                    let granted = await AVCaptureDevice.requestAccess(for: .video)
                    if wasUndetermined {
                        MoneyFunnel.shared.recordPermissionOutcome(
                            appID: HalviTelemetry.config.appID,
                            kind: .camera,
                            granted: granted,
                            stepIndex: 3,
                            stepID: "camera_permission",
                            flowVersion: "v1"
                        )
                    }
                } else {
                    try? await Task.sleep(for: .milliseconds(220))
                }
                if !paywallOnly {
                    MoneyFunnel.shared.recordOnboardingCompleted(
                        appID: HalviTelemetry.config.appID,
                        flowVersion: "v1",
                        intent: handoffLook.id
                    )
                }
                asking = false
                onFinish(handoffLook, true)
            }
        }
    }

    // MARK: - Bundled High-Res Samples & Stock Traits

    static func sampleImage(for look: Look) -> UIImage? {
        guard let path = Bundle.main.path(forResource: "onb-\(look.id)", ofType: "heic")
            ?? Bundle.main.path(forResource: "card-\(look.id)", ofType: "heic")
            ?? Bundle.main.path(forResource: "\(look.id)-2", ofType: "heic")
            ?? Bundle.main.path(forResource: "\(look.id)-1", ofType: "heic") else { return nil }
        return UIImage(contentsOfFile: path)
    }

    static func splitFilmImage(for look: Look) -> UIImage? {
        guard let path = Bundle.main.path(forResource: "onb-split-\(look.id)", ofType: "heic") else {
            return sampleImage(for: look)
        }
        return UIImage(contentsOfFile: path)
    }

    static func splitOriginalImage(for _: Look) -> UIImage? {
        guard let path = Bundle.main.path(forResource: "onb-split-orig-man", ofType: "heic") else { return nil }
        return UIImage(contentsOfFile: path)
    }

    static func stockTraits(for look: Look) -> [String] {
        switch look.id {
        case "cine": [String(localized: "Warm crimson glow"), String(localized: "Deep teal shadows"), String(localized: "Original preserved")]
        case "compact": [String(localized: "Golden highlights"), String(localized: "Natural skin tones"), String(localized: "Original preserved")]
        case "square": [String(localized: "Creamy pastel light"), String(localized: "Ultra-fine 120 grain"), String(localized: "Original preserved")]
        case "halfframe": [String(localized: "Editorial primaries"), String(localized: "Warm honey glow"), String(localized: "Original preserved")]
        case "mono": [String(localized: "Anchored rich blacks"), String(localized: "Silver-gelatin grain"), String(localized: "Original preserved")]
        default: [String(localized: "True film color"), String(localized: "Organic grain"), String(localized: "Original preserved")]
        }
    }
}

/// Minimal brightline viewfinder corner brackets for Beat 4's darkroom camera preview.
nonisolated private struct ViewfinderCorners: Shape {
    let inset: CGFloat
    let leg: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + leg)); p.addLine(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + leg, y: r.minY))
        p.move(to: CGPoint(x: r.maxX - leg, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + leg))
        p.move(to: CGPoint(x: r.minX, y: r.maxY - leg)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX + leg, y: r.maxY))
        p.move(to: CGPoint(x: r.maxX - leg, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - leg))
        return p
    }
}

/// Tactile film-stock dial matching Halvi's darkroom camera strip: drag horizontally or tap any camera notch
/// with crisp mechanical detent haptics. Both ruler ticks and recessed studio camera tiles glide together under the needle.
private struct FilmDial: View {
    let stocks: [Look]
    @Binding var index: Int
    @Binding var offset: Double
    @Binding var fineTick: Int

    @State private var dragStartIndex = 0
    @State private var lastFine = 0
    @State private var dragging = false

    private static let amber = Color(red: 1.0, green: 0.62, blue: 0.22)

    var body: some View {
        let continuous = Double(index) + offset
        GeometryReader { g in
            let w = g.size.width
            let pxPerStock = max(w * 0.215, 72)

            FilmDialWheel(
                stocks: stocks,
                position: continuous,
                selectedIndex: index,
                pxPerStock: pxPerStock,
                amber: Self.amber
            ) { tappedIndex in
                withAnimation(MoneyOnboardingSpring.press) {
                    index = tappedIndex
                    offset = 0
                }
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { v in
                        guard abs(v.translation.width) >= abs(v.translation.height) * 0.7 else { return }
                        if !dragging {
                            dragging = true
                            dragStartIndex = index
                            lastFine = index * 5
                        }
                        let delta = -v.translation.width / pxPerStock
                        let raw = min(max(Double(dragStartIndex) + delta, 0), Double(stocks.count - 1))
                        let snapped = Int(raw.rounded())
                        let fine = Int((raw * 5).rounded())
                        if fine != lastFine {
                            lastFine = fine
                            fineTick += 1
                        }
                        if snapped != index { index = snapped }
                        offset = raw - Double(index)
                    }
                    .onEnded { _ in
                        guard dragging else { return }
                        dragging = false
                        withAnimation(MoneyOnboardingSpring.press) { offset = 0 }
                    }
            )
        }
        .frame(height: 116)
    }
}

/// Animatable ruler + synchronized recessed studio camera tiles matching the approved Fable darkroom dial.
private struct FilmDialWheel: View, Animatable {
    let stocks: [Look]
    var position: Double
    let selectedIndex: Int
    let pxPerStock: Double
    let amber: Color
    let onSelect: (Int) -> Void

    nonisolated var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(white: 0.08))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.09), lineWidth: 0.75))

                Canvas { ctx, size in
                    let midX = size.width / 2
                    let ticksPerStock = 5
                    let totalTicks = (stocks.count - 1) * ticksPerStock
                    for t in -8...(totalTicks + 8) {
                        let stockPos = Double(t) / Double(ticksPerStock)
                        let x = midX + (stockPos - position) * pxPerStock
                        guard x > 6 && x < size.width - 6 else { continue }
                        let edgeFade = min(1, min(x, size.width - x) / (size.width * 0.18))
                        let isMajor = t >= 0 && t <= totalTicks && t % ticksPerStock == 0
                        let nearCenter = max(0, 1 - abs(x - midX) / 28)
                        let tickH: Double = isMajor ? 20 : 10
                        let tickW: Double = isMajor ? 2.0 : 1.1
                        let rect = CGRect(x: x - tickW / 2, y: (size.height - tickH) / 2, width: tickW, height: tickH)
                        let alpha = (isMajor ? 0.55 + 0.45 * nearCenter : 0.24 + 0.24 * nearCenter) * edgeFade
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 1), with: .color(Color.white.opacity(alpha)))
                    }
                    var needle = Path()
                    needle.move(to: CGPoint(x: midX - 4.5, y: 3)); needle.addLine(to: CGPoint(x: midX + 4.5, y: 3)); needle.addLine(to: CGPoint(x: midX, y: 8.5))
                    needle.closeSubpath()
                    let bottom = size.height - 3
                    needle.move(to: CGPoint(x: midX - 4.5, y: bottom)); needle.addLine(to: CGPoint(x: midX + 4.5, y: bottom)); needle.addLine(to: CGPoint(x: midX, y: bottom - 5.5))
                    needle.closeSubpath()
                    ctx.fill(needle, with: .color(amber))
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .frame(height: 44)
            .accessibilityElement()
            .accessibilityLabel("Film stock dial")
            .accessibilityValue(stocks[selectedIndex].name)
            .accessibilityIdentifier("onboarding dial")
            .accessibilityAdjustableAction { d in
                let next = min(max(selectedIndex + (d == .increment ? 1 : -1), 0), stocks.count - 1)
                if next != selectedIndex { onSelect(next) }
            }

            GeometryReader { g in
                let midX = g.size.width / 2
                let slotW = min(max(pxPerStock - 4, 64), 78)
                ZStack {
                    ForEach(Array(stocks.enumerated()), id: \.element.id) { i, look in
                        let dist = abs(Double(i) - position)
                        let proximity = max(0, 1 - dist)
                        let x = midX + (Double(i) - position) * pxPerStock
                        let active = i == selectedIndex
                        Button { onSelect(i) } label: {
                            VStack(spacing: 5) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color(white: 0.07 + 0.04 * proximity))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .stroke(Color.white.opacity(0.09 + 0.14 * proximity), lineWidth: 0.9)
                                        )
                                    CameraBody(kind: look.kind)
                                        .frame(width: 44, height: 30)
                                        .brightness(0.10 * proximity)
                                        .opacity(0.55 + 0.45 * proximity)
                                }
                                .frame(width: 56, height: 40)

                                Text(shortName(look))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(proximity > 0.55 ? Color.black : Color.white.opacity(0.65))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .padding(.horizontal, 8)
                                    .frame(height: 19)
                                    .background(Capsule().fill(Color.white.opacity(proximity > 0.55 ? 1.0 : 0.0)))
                            }
                            .frame(width: slotW, height: 66)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .position(x: x, y: 33)
                        .accessibilityLabel(look.name)
                        .accessibilityIdentifier("onboarding stock \(look.id)")
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
                .frame(width: g.size.width, height: 66)
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.0),
                            .init(color: .clear, location: 0.07),
                            .init(color: .black, location: 0.24),
                            .init(color: .black, location: 0.76),
                            .init(color: .clear, location: 0.93),
                            .init(color: .clear, location: 1.0)
                        ],
                        startPoint: .leading, endPoint: .trailing
                    )
                )
            }
            .frame(height: 66)
        }
    }

    private func shortName(_ look: Look) -> String {
        switch look.id {
        case "compact": "P&S"
        case "square": "120"
        case "cine": "Cine"
        case "halfframe": "Half"
        case "mono": "Mono"
        default: look.name
        }
    }
}
