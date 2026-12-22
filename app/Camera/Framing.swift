import CoreImage

/// Where the photo sits in the viewfinder: the card shows the lens's whole scene, as Dazz Cam's does, and the frame
/// inside it is the photo: the focal length's share of the scene, cut to the camera's format and kept inside the card.
/// A share is of the scene's short and long sides, centred; the shot is cut by the same share, so the photo is the frame.
nonisolated enum Framing {
    static let field = 3.0 / 4

    static func share(_ format: Look.Format, crop: Double, card: Double) -> (short: Double, long: Double) {
        let r = upright(format)
        var short = min(crop * field, crop * r), long = short / r
        let k = min(1, min(field, card) / short, min(1, field / card) / long)
        short *= k; long *= k
        return (short / field, long)
    }

    static func upright(_ format: Look.Format) -> Double {
        switch format {
        case .ratio(let x): 1 / x
        case .square: 1
        }
    }

    static func cut(_ img: CIImage, _ share: (short: Double, long: Double)) -> CIImage {
        let e = img.extent, upright = e.width <= e.height
        let w = (e.width * (upright ? share.short : share.long)).rounded(), h = (e.height * (upright ? share.long : share.short)).rounded()
        let r = CGRect(x: e.minX + ((e.width - w) / 2).rounded(), y: e.minY + ((e.height - h) / 2).rounded(), width: w, height: h)
        return img.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY))
    }

    static let lensNames: [(zoom: Double, mm: Int)] = [(0.5, 13), (1, 24), (2, 48), (3, 77), (4, 100), (5, 120)]

    static func mm(_ focal: Double) -> String {
        if let n = lensNames.first(where: { abs($0.zoom * 24 - focal) < 0.5 }) { return "\(n.mm)" }
        return "\(Int(focal.rounded()))"
    }
}
