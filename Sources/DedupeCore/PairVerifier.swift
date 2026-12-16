import Foundation
import CoreGraphics

/// A small grayscale copy of a photo (long side ≤ 96 px, aspect ratio kept).
struct GrayPatch: Sendable {
    let width: Int
    let height: Int
    let pixels: [Float]          // row-major, 0…255

    init?(cgImage: CGImage) {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else { return nil }
        var bytes = [UInt8](repeating: 255, count: w * h)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress,
                                          width: w,
                                          height: h,
                                          bitsPerComponent: 8,
                                          bytesPerRow: w,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            let rect = CGRect(x: 0, y: 0, width: w, height: h)
            context.interpolationQuality = .high
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(rect)
            context.draw(cgImage, in: rect)
            return true
        }
        guard drawn else { return nil }
        self.width = w
        self.height = h
        self.pixels = bytes.map { Float($0) }
    }
}

private final class PatchBox {
    let patch: GrayPatch
    init(_ patch: GrayPatch) { self.patch = patch }
}

/// Decodes and caches patches while pairs are being verified. A photo that appears in many
/// candidate pairs (a burst of 30 shots) is decoded once.
final class PatchStore: @unchecked Sendable {
    static let longSide = 96
    private let cache = NSCache<NSString, PatchBox>()

    init() { cache.countLimit = 3000 }          // ≈ 9 KB (UInt8) … 37 KB (Float) each

    func patch(for record: ImageRecord) -> GrayPatch? {
        let key = record.id as NSString
        if let hit = cache.object(forKey: key) { return hit.patch }
        guard let cg = ThumbnailService.makeThumbnail(url: record.url, maxPixelSize: Self.longSide),
              let patch = GrayPatch(cgImage: cg) else { return nil }
        cache.setObject(PatchBox(patch), forKey: key)
        return patch
    }
}

/// Answers "is B the same picture as A, possibly cropped, re-framed, re-exposed or
/// colour-graded?". Mirrors `Tools/verify_prototype.py`.
///
/// The smaller picture is searched inside the bigger one: a window with the crop's aspect ratio
/// slides over it at six zoom levels. Each window and the crop are brightness/contrast
/// normalised (z-scored) before comparing, so exposure and colour edits do not matter, only the
/// layout of light and dark. Result: the smallest RMS difference. 0 = identical picture,
/// ≈ 1.4 = unrelated. Both directions are tried (B inside A, A inside B).
enum PairVerifier {
    static let gridWidth = 32
    static let scales: [Double] = [1.0, 0.9, 0.8, 0.7, 0.6, 0.5]

    static func residual(_ a: GrayPatch, _ b: GrayPatch) -> Double {
        min(directional(container: a, crop: b), directional(container: b, crop: a))
    }

    static func directional(container: GrayPatch, crop: GrayPatch) -> Double {
        let cw = Double(container.width), ch = Double(container.height)
        let kw = Double(crop.width), kh = Double(crop.height)
        let aspect = kw / kh

        // Largest window with the crop's aspect ratio that fits inside the container.
        let fullW: Double, fullH: Double
        if aspect >= cw / ch {
            fullW = cw; fullH = cw / aspect
        } else {
            fullH = ch; fullW = ch * aspect
        }

        let gw = gridWidth
        let gh = min(48, max(8, Int((Double(gw) / aspect).rounded())))
        var reference = sample(crop, x0: 0, y0: 0, w: kw, h: kh, gw: gw, gh: gh)
        normalise(&reference)

        var best = Double.greatestFiniteMagnitude
        for scale in scales {
            let ww = fullW * scale, hh = fullH * scale
            let slackX = cw - ww, slackY = ch - hh
            let nx = slackX < 1 ? 1 : min(13, Int(slackX) + 1)
            let ny = slackY < 1 ? 1 : min(13, Int(slackY) + 1)
            for ix in 0..<nx {
                let x0 = nx == 1 ? 0 : slackX * Double(ix) / Double(nx - 1)
                for iy in 0..<ny {
                    let y0 = ny == 1 ? 0 : slackY * Double(iy) / Double(ny - 1)
                    var window = sample(container, x0: x0, y0: y0, w: ww, h: hh, gw: gw, gh: gh)
                    normalise(&window)
                    var sum: Float = 0
                    for i in 0..<window.count {
                        let d = window[i] - reference[i]
                        sum += d * d
                    }
                    let rms = Double((sum / Float(window.count)).squareRoot())
                    if rms < best { best = rms }
                }
            }
        }
        return best
    }

    /// Bilinear sampling of a `w`×`h` region of the patch on a `gw`×`gh` grid (edges clamp).
    static func sample(_ p: GrayPatch, x0: Double, y0: Double, w: Double, h: Double,
                       gw: Int, gh: Int) -> [Float] {
        var out = [Float](repeating: 0, count: gw * gh)
        let maxX = Double(p.width - 1), maxY = Double(p.height - 1)
        for j in 0..<gh {
            let y = min(max(y0 + (Double(j) + 0.5) * h / Double(gh) - 0.5, 0), maxY)
            let yi = Int(y)
            let yj = min(yi + 1, p.height - 1)
            let fy = Float(y - Double(yi))
            for i in 0..<gw {
                let x = min(max(x0 + (Double(i) + 0.5) * w / Double(gw) - 0.5, 0), maxX)
                let xi = Int(x)
                let xj = min(xi + 1, p.width - 1)
                let fx = Float(x - Double(xi))
                let a = p.pixels[yi * p.width + xi]
                let b = p.pixels[yi * p.width + xj]
                let c = p.pixels[yj * p.width + xi]
                let d = p.pixels[yj * p.width + xj]
                out[j * gw + i] = (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy
            }
        }
        return out
    }

    /// z-score: removes brightness and contrast differences.
    static func normalise(_ values: inout [Float]) {
        let n = Float(values.count)
        var mean: Float = 0
        for v in values { mean += v }
        mean /= n
        var variance: Float = 0
        for v in values { variance += (v - mean) * (v - mean) }
        let sd = (variance / n).squareRoot() + 1e-3
        for i in 0..<values.count { values[i] = (values[i] - mean) / sd }
    }
}
