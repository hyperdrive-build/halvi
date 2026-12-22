import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Develop again, as Dazz Cam's import: the library in the system's own picker, which needs no permission, under a
/// title with close, and a round check at the foot, left, that turns green with the count, placed and sized as
/// Dazz's (its centre at 0.155 of the width, 0.16 of it across); each photo picked then develops through the camera in use.
struct Import: View {
    let picked: ([PhotosPickerItem]) -> Void
    @State private var items: [PhotosPickerItem] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { g in
            sheet(check: g.size.width * 0.16, left: g.size.width * (0.155 - 0.08))
        }
    }

    private func sheet(check d: Double, left: Double) -> some View {
        ZStack(alignment: .bottomLeading) {
            VStack(spacing: 0) {
                ZStack {
                    Text("Recents").font(.headline).foregroundStyle(.white)
                    HStack {
                        Spacer()
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                                .frame(width: 34, height: 34).background(Circle().fill(Color.white.opacity(0.14)))
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Close")
                    }
                    .padding(.horizontal, 10)
                }
                .frame(height: 52)
                PhotosPicker("", selection: $items, maxSelectionCount: nil, selectionBehavior: .continuousAndOrdered,
                             matching: .images, preferredItemEncoding: .current)
                    .photosPickerStyle(.inline)
                    .photosPickerAccessoryVisibility(.hidden, edges: .all)
                    .photosPickerDisabledCapabilities([.selectionActions, .stagingArea])
                    .frame(maxHeight: .infinity)
            }
            Button {
                let chosen = items
                dismiss()
                picked(chosen)
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "checkmark").font(.system(size: d * 0.36, weight: .semibold))
                        .foregroundStyle(items.isEmpty ? Color.white.opacity(0.4) : .white)
                        .frame(width: d, height: d)
                        .background(Circle().fill(items.isEmpty ? Color(white: 0.2) : Color(red: 0.2, green: 0.78, blue: 0.35)))
                    if !items.isEmpty {
                        Text("\(items.count)").font(.system(size: 12, weight: .bold)).foregroundStyle(.black)
                            .frame(minWidth: 18, minHeight: 18).background(Capsule().fill(.white))
                            .offset(x: 4, y: -4)
                    }
                }
            }
            .disabled(items.isEmpty)
            .accessibilityLabel("Develop")
            .accessibilityValue("\(items.count)")
            .padding(.leading, left)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
    }
}

struct HEIC: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .heic) { received in
            HEIC(data: try ImportedImageFile.loadBounded(from: received.file))
        }
    }
}

/// Streams picked images (including 48MP ProRAW/DNG) from disk via CGImageSource inside autoreleasepool
/// so massive imports never spike RAM or Jetsam on 4 GB devices like iPhone 12.
struct ImportedImageFile: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            ImportedImageFile(data: try Self.loadBounded(from: received.file))
        }
    }

    nonisolated static func loadBounded(from url: URL, maxDimension: Int = 4032) throws -> Data {
        try autoreleasepool {
            let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
            if let src = CGImageSourceCreateWithURL(url as CFURL, srcOpts as CFDictionary) {
                let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [String: Any]
                let pw = (props?[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
                let ph = (props?[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0
                let count = CGImageSourceGetCount(src)
                let tiff = props?[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
                let isHalviMulti = count > 1 && (tiff?[kCGImagePropertyTIFFSoftware as String] as? String) == Darkroom.keeps
                // Preserve compact photos and Halvi's embedded-original multi-image HEICs untouched.
                if isHalviMulti || (fileSize > 0 && fileSize <= 14_000_000 && max(pw, ph) <= maxDimension) {
                    return try Data(contentsOf: url, options: .mappedIfSafe)
                }
                // Stream-downsample oversized 48MP/RAW photos without decoding the full buffer into RAM.
                let thumbOpts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: false,
                    kCGImageSourceThumbnailMaxPixelSize: maxDimension,
                ]
                if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) {
                    let out = NSMutableData()
                    if let dest = CGImageDestinationCreateWithData(out, UTType.heic.identifier as CFString, 1, nil) {
                        var meta: [String: Any] = [:]
                        if let gps = props?[kCGImagePropertyGPSDictionary as String] { meta[kCGImagePropertyGPSDictionary as String] = gps }
                        if let iptc = props?[kCGImagePropertyIPTCDictionary as String] { meta[kCGImagePropertyIPTCDictionary as String] = iptc }
                        var newTiff = tiff ?? [:]
                        newTiff[kCGImagePropertyTIFFOrientation as String] = 1
                        meta[kCGImagePropertyTIFFDictionary as String] = newTiff
                        var newExif = props?[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
                        newExif[kCGImagePropertyExifPixelXDimension as String] = cg.width
                        newExif[kCGImagePropertyExifPixelYDimension as String] = cg.height
                        meta[kCGImagePropertyExifDictionary as String] = newExif
                        meta[kCGImagePropertyOrientation as String] = 1
                        meta[kCGImageDestinationLossyCompressionQuality as String] = 0.92
                        CGImageDestinationAddImage(dest, cg, meta as CFDictionary)
                        if CGImageDestinationFinalize(dest) {
                            return out as Data
                        }
                    }
                }
            }
            return try Data(contentsOf: url, options: .mappedIfSafe)
        }
    }
}
