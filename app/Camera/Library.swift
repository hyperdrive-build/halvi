import CoreImage
import MoneyKit
import Photos
import UniformTypeIdentifiers

/// Saves to the photo library with add-only access: the clean original as the photo, the film version as its edit,
/// so Photos' Revert brings the original back.
nonisolated enum Library {
    static let format = "com.dark.camera"
    static let on = UserDefaults.standard.object(forKey: "library") == nil || UserDefaults.standard.bool(forKey: "library")

    static var isAuthorized: Bool {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "denyPhotos") { return false }
        #endif
        let s = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        return s == .authorized || s == .limited
    }

    static func allowed() async -> Bool {
        #if targetEnvironment(simulator)
        if UserDefaults.standard.bool(forKey: "denyPhotos") { return false }
        #endif
        switch PHPhotoLibrary.authorizationStatus(for: .addOnly) {
        case .authorized, .limited: return true
        case .notDetermined:
            let s = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            let ok = s == .authorized || s == .limited
            await MainActor.run {
                MoneyFunnel.shared.recordPermissionOutcome(
                    appID: HalviTelemetry.config.appID,
                    kind: .photos,
                    granted: ok,
                    stepID: "photos_save"
                )
            }
            return ok
        default: return false
        }
    }

    static func save(original: Data, developed: CGImage, heif ready: Data? = nil, look: Look, shot: Shot) async throws {
        let dr = Darkroom.shared
        guard let heif = ready ?? dr.heif(developed, keeping: original) else { throw CocoaError(.fileWriteUnknown) }
        let edit = try JSONSerialization.data(withJSONObject: [
            "camera": look.id, "seed": String(shot.seed), "stamp": shot.stamp, "date": shot.date.timeIntervalSince1970,
        ])
        let failed = Failure()
        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCreationRequest.forAsset()
            req.creationDate = shot.date
            req.addResource(with: .photo, data: original, options: nil)
            guard let placeholder = req.placeholderForCreatedAsset else { return }
            let out = PHContentEditingOutput(placeholderForCreatedAsset: placeholder)
            out.adjustmentData = PHAdjustmentData(formatIdentifier: format, formatVersion: "1", data: edit)
            do {
                if out.supportedRenderedContentTypes.contains(.heic) {
                    try heif.write(to: try out.renderedContentURL(for: .heic))
                } else if let jpeg = dr.jpeg(developed) {
                    try jpeg.write(to: out.renderedContentURL)
                }
                req.contentEditingOutput = out
            } catch { failed.error = error }
        }
        if let e = failed.error { throw e }
    }

    private final class Failure: @unchecked Sendable { var error: Error? }
}
