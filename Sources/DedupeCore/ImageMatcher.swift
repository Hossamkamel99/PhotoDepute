import Foundation

/// Hash-level comparison of two images. Exactly mirrors `classify()` in
/// `Tools/validate_algorithm.py` for the "visually identical" tier.
///
/// Hashes are fast but they are NOT reliable for crops and edits (a crop scored 66 % while two
/// unrelated photos scored 73 %), so they only *nominate* candidate pairs for the pixel verifier.
/// The one exception is "visually identical": the strict criteria below (hashes, a 16×16
/// signature, colour and aspect ratio all agreeing) are safe to accept without verification.
public enum ImageMatcher {

    struct Measure {
        let pDistance: Int
        let dDistance: Int
        let averageDistance: Double
        let pixelDifference: Double
        let cellDifference: Int
        let chromaDifference: Double
        let aspectDifference: Double
    }

    static func measure(_ a: ImageRecord, _ b: ImageRecord) -> Measure {
        let p = PerceptualHash.hamming(a.fingerprint.pHash, b.fingerprint.pHash)
        let d = PerceptualHash.hamming(a.fingerprint.dHash, b.fingerprint.dHash)
        let signature = PerceptualHash.signatureDifference(a.fingerprint.signature, b.fingerprint.signature)
        let chroma = PerceptualHash.chromaDifference(a.fingerprint.chroma, b.fingerprint.chroma)
        let aspect = abs(a.aspectRatio / max(b.aspectRatio, 0.0001) - 1)
        return Measure(pDistance: p, dDistance: d,
                       averageDistance: Double(p + d) / 2,
                       pixelDifference: signature.mean,
                       cellDifference: signature.max,
                       chromaDifference: chroma,
                       aspectDifference: aspect)
    }

    static func isVisuallyIdentical(_ m: Measure, _ t: MatchThresholds) -> Bool {
        m.averageDistance <= t.identicalMaxAverageDistance
            && m.pDistance <= t.identicalMaxSingleDistance
            && m.dDistance <= t.identicalMaxSingleDistance
            && m.pixelDifference <= t.identicalMaxPixelDifference
            && m.cellDifference <= t.identicalMaxCellDifference
            && m.chromaDifference <= t.identicalMaxChromaDifference
            && m.aspectDifference <= t.aspectRatioTolerance
    }

    /// Close enough to be worth a pixel verification as a possible edit / crop.
    static func isEditCandidate(_ m: Measure, _ t: MatchThresholds) -> Bool {
        m.averageDistance <= t.candidateMaxAverageDistance
            && m.pDistance <= t.queryRadius
            && m.dDistance <= t.queryRadius
    }

    /// Close enough (by the slider) to be a look-alike neighbouring shot.
    static func isNeighborCandidate(_ m: Measure, _ t: MatchThresholds) -> Bool {
        m.averageDistance <= t.similarMaxAverageDistance
            && m.pDistance <= t.neighborRadius
            && m.dDistance <= t.neighborRadius
    }

    /// 100 only for byte-identical files; everything else is capped at 99.9.
    static func hashSimilarity(_ m: Measure) -> Double {
        min(99.9, max(0, 100 * (1 - m.averageDistance / 64)))
    }

    /// Similarity shown for a pixel-verified pair (residual 0 → 99.9, 0.35 → ~81, 0.64 → ~64).
    static func residualSimilarity(_ residual: Double) -> Double {
        min(99.9, max(0, 100 * (1 - residual / 1.8)))
    }
}
