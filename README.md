# Halvi

[![License: MIT](https://img.shields.io/badge/License-MIT-16a34a?style=flat)](LICENSE) [![Swift 6 + Metal](https://img.shields.io/badge/Swift%206-Metal%2016--bit%20RAW-0f172a?style=flat)](https://halvicam.com) [![iOS 18+](https://img.shields.io/badge/Platform-iOS%2018%2B-005cc5?style=flat)](https://halvicam.com) [![100% On-Device](https://img.shields.io/badge/Processing-100%25%20On--Device-0f766e?style=flat)](https://halvicam.com)

Native Swift 6 + Metal 16-bit RAW film emulation camera for iOS 18+ — physically inspired grain, highlight halation, and color science running 100% on-device.

<p align="center">
  <img src="assets/hero.png" alt="Halvi — Native Metal 16-bit film emulation camera for iPhone" width="100%" />
</p>

## Highlights

- **Custom Metal Shaders (`.metal`):** Real-time 16-bit film color science, highlight halation, and organic grain rendered directly on the GPU — zero third-party LUT packs.
- **Native Pro Camera Viewfinder (`app/`):** Tactile exposure, focus, and stock switching built in SwiftUI + AVFoundation.
- **100% On-Device & Private:** Every photo is developed locally on your iPhone with zero cloud uploads or API costs.
- **Reversible Free Early Access:** Powered by open-source [MoneyKit](https://github.com/hyperdrive-build/moneykit).

<p align="center">
  <img src="assets/preview.png" alt="Halvi Cine 800T 4K export and darkroom workflow on iPhone" width="380" />
</p>

Website & Interactive Film Lab: **[halvicam.com](https://halvicam.com)** · **[halvicam.com/lab/](https://halvicam.com/lab/)**

## Build

Requires Xcode 16+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
cd app && xcodegen generate
open Camera.xcodeproj
```

## License

MIT — see [LICENSE](LICENSE).
