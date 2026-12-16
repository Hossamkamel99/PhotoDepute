import Foundation

/// Pure math for perceptual fingerprints. No image I/O happens here, so it is trivially testable.
///
/// Pipeline (mirrored 1:1 by `Tools/validate_algorithm.py`):
///   64×64 sRGB render → luma → box-resample to 32×32 (pHash), 9×8 (dHash), 16×16 (signature)
///                    → colour cast grid 4×4
public enum PerceptualHash {

    // MARK: Fingerprint construction

    /// - Parameter rgba64: 64×64 pixels, 4 bytes each (R, G, B, A), row-major, opaque.
    public static func fingerprint(rgba64 rgba: [UInt8]) -> Fingerprint {
        precondition(rgba.count == 64 * 64 * 4, "expected a 64×64 RGBA buffer")

        var red = [Double](repeating: 0, count: 4096)
        var green = [Double](repeating: 0, count: 4096)
        var blue = [Double](repeating: 0, count: 4096)
        var luma = [Double](repeating: 0, count: 4096)
        for i in 0..<4096 {
            let r = Double(rgba[i * 4])
            let g = Double(rgba[i * 4 + 1])
            let b = Double(rgba[i * 4 + 2])
            red[i] = r; green[i] = g; blue[i] = b
            luma[i] = 0.299 * r + 0.587 * g + 0.114 * b
        }

        let gray32 = boxResize(luma, width: 64, height: 64, toWidth: 32, toHeight: 32)
        let gray9x8 = boxResize(luma, width: 64, height: 64, toWidth: 9, toHeight: 8)
        let gray16 = boxResize(luma, width: 64, height: 64, toWidth: 16, toHeight: 16)

        let signature = gray16.map { UInt8(max(0, min(255, $0.rounded()))) }

        // Colour casts (R−G and B−G) on a 4×4 grid.
        var chroma: [Int8] = []
        for pair in 0..<2 {
            var diff = [Double](repeating: 0, count: 4096)
            for i in 0..<4096 {
                diff[i] = (pair == 0 ? red[i] : blue[i]) - green[i]
            }
            let grid = boxResize(diff, width: 64, height: 64, toWidth: 4, toHeight: 4)
            chroma.append(contentsOf: grid.map { Int8(max(-127, min(127, $0.rounded()))) })
        }

        return Fingerprint(pHash: perceptualHash(gray32: gray32),
                           dHash: differenceHash(gray9x8: gray9x8),
                           signature: signature,
                           chroma: chroma)
    }

    // MARK: Resampling

    /// Area-average ("box") resampling with integer cell borders.
    /// Deterministic and resolution independent, which is exactly what we want for hashing.
    public static func boxResize(_ src: [Double], width sw: Int, height sh: Int,
                                 toWidth dw: Int, toHeight dh: Int) -> [Double] {
        var out = [Double](repeating: 0, count: dw * dh)
        for dy in 0..<dh {
            let y0 = dy * sh / dh
            let y1 = max(y0 + 1, (dy + 1) * sh / dh)
            for dx in 0..<dw {
                let x0 = dx * sw / dw
                let x1 = max(x0 + 1, (dx + 1) * sw / dw)
                var sum = 0.0
                var count = 0.0
                for y in y0..<y1 {
                    for x in x0..<x1 {
                        sum += src[y * sw + x]
                        count += 1
                    }
                }
                out[dy * dw + dx] = sum / count
            }
        }
        return out
    }

    // MARK: pHash

    /// cosTable[u][x] = cos((2x + 1)·u·π / 64) for the 8 lowest frequencies of a 32-point DCT-II.
    private static let cosTable: [[Double]] = {
        var table = [[Double]](repeating: [Double](repeating: 0, count: 32), count: 8)
        for u in 0..<8 {
            for x in 0..<32 {
                table[u][x] = cos(Double(2 * x + 1) * Double(u) * Double.pi / 64.0)
            }
        }
        return table
    }()

    /// Classic pHash: 32×32 grayscale → 2-D DCT → keep the 8×8 lowest frequencies →
    /// bit = coefficient > median (median taken over the 63 AC terms).
    public static func perceptualHash(gray32: [Double]) -> UInt64 {
        precondition(gray32.count == 32 * 32)

        // Separable DCT, but only the 8 frequencies we need: first along x for every row…
        var rowDCT = [Double](repeating: 0, count: 32 * 8)       // [y][u]
        for y in 0..<32 {
            for u in 0..<8 {
                var sum = 0.0
                for x in 0..<32 { sum += gray32[y * 32 + x] * cosTable[u][x] }
                rowDCT[y * 8 + u] = sum
            }
        }
        // …then along y.
        var coefficients = [Double](repeating: 0, count: 64)      // [v][u]
        for v in 0..<8 {
            for u in 0..<8 {
                var sum = 0.0
                for y in 0..<32 { sum += rowDCT[y * 8 + u] * cosTable[v][y] }
                coefficients[v * 8 + u] = sum
            }
        }

        let sortedAC = coefficients.dropFirst().sorted()          // 63 values, DC excluded
        let median = sortedAC[sortedAC.count / 2]
        var hash: UInt64 = 0
        for i in 0..<64 where coefficients[i] > median {
            hash |= UInt64(1) << UInt64(i)
        }
        return hash
    }

    // MARK: dHash

    /// dHash: 9×8 grayscale; bit = (left pixel < right pixel), 8 comparisons per row.
    public static func differenceHash(gray9x8: [Double]) -> UInt64 {
        precondition(gray9x8.count == 9 * 8)
        var hash: UInt64 = 0
        var bit: UInt64 = 0
        for row in 0..<8 {
            for col in 0..<8 {
                if gray9x8[row * 9 + col] < gray9x8[row * 9 + col + 1] {
                    hash |= UInt64(1) << bit
                }
                bit += 1
            }
        }
        return hash
    }

    // MARK: Distances

    @inline(__always)
    public static func hamming(_ a: UInt64, _ b: UInt64) -> Int {
        (a ^ b).nonzeroBitCount
    }

    /// Mean and maximum absolute difference between two equally long luminance signatures.
    public static func signatureDifference(_ a: [UInt8], _ b: [UInt8]) -> (mean: Double, max: Int) {
        let count = min(a.count, b.count)
        guard count > 0 else { return (255, 255) }
        var total = 0
        var maximum = 0
        for i in 0..<count {
            let d = abs(Int(a[i]) - Int(b[i]))
            total += d
            if d > maximum { maximum = d }
        }
        return (Double(total) / Double(count), maximum)
    }

    /// Mean absolute difference between two chroma grids.
    public static func chromaDifference(_ a: [Int8], _ b: [Int8]) -> Double {
        let count = min(a.count, b.count)
        guard count > 0 else { return 255 }
        var total = 0
        for i in 0..<count { total += abs(Int(a[i]) - Int(b[i])) }
        return Double(total) / Double(count)
    }
}
