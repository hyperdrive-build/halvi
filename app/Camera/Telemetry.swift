import Foundation
import MoneyKit

/// Shared MoneyKit telemetry, StoreKit entitlements, aggregate error reporting, and in-app feedback for Halvi.
@MainActor
enum HalviTelemetry {
    static let termsURL = URL(string: "https://halvicam.com/terms/")!
    static let privacyURL = URL(string: "https://halvicam.com/privacy/")!
    static let supportURL = URL(string: "https://halvicam.com/")!

    static let config = MoneyKitConfig(
        appID: "halvi",
        appName: "Halvi",
        tierBadge: "PRO",
        heroSystemImage: "camera.aperture",
        annualProductID: "com.dark.camera.pro.annual",
        lifetimeProductID: "com.dark.camera.pro.lifetime",
        exitOfferProductID: nil,
        enableDismissExitOffer: true,
        termsURL: termsURL,
        privacyURL: privacyURL,
        headline: "Shoot with three more cameras",
        trialTodayDetail: "Cine · Square 120 · Toy",
        benefits: [],
        theme: PaywallTheme(accentHex: 0xFF9E38, appearance: .dark, cornerRadius: 16),
        reviewPrompt: ReviewPromptConfig(key: "halvi.review.v1", minDelightEvents: 2, minDistinctDays: 1),
        reverseTrialDays: 1
    )

    static let store: MoneyStore = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-previewStore") {
            return MoneyStore.preview(
                config: config,
                annualPrice: 14.99,
                monthlyPrice: nil,
                lifetimePrice: 29.99,
                trialDays: 7,
                isPro: false
            )
        }
        #endif
        return MoneyStore(config: config)
    }()
    static let feedback = FeedbackStore(config: config)
    static let review: DelightReviewPrompt = store.reviewPrompt

    /// True when the user owns Halvi Pro (or when a DEBUG UI test explicitly launches with `-unlockPro`).
    static var isProUnlocked: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-unlockPro") { return true }
        #endif
        return store.isPro
    }
}
