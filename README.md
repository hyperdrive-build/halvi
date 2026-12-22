# Halvi

Native Swift 6 + Metal 16-bit RAW film emulation camera for iOS 18+ — physically inspired grain, halation, and color science running 100% on-device.

Website: [halvicam.com](https://halvicam.com)

## Highlights

- **Custom Metal Shaders (`.metal`):** Real-time 16-bit film color science, highlight halation, and organic grain rendered directly on the GPU — zero third-party LUT packs.
- **Native Pro Camera Viewfinder (`app/`):** Tactile exposure, focus, and stock switching built in SwiftUI + AVFoundation.
- **100% On-Device & Private:** Every photo is developed locally on your iPhone with zero cloud uploads or API costs.
- **Reversible Free Early Access:** Powered by open-source [MoneyKit](https://github.com/pjchavarria/moneykit).

## Build

Requires Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
cd app && xcodegen generate
open Camera.xcodeproj
```

## License

MIT — see [LICENSE](LICENSE).
