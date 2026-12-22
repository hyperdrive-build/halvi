import SwiftUI

@main
struct CameraApp: App {
    init() {
        _ = HalviTelemetry.store
    }

    var body: some Scene {
        WindowGroup {
            CameraScreen()
                .preferredColorScheme(.dark)
        }
    }
}
