import Foundation

/// All numeric thresholds used to classify a pair of images.
///
/// Three layers, cheapest first:
///  1. **Hashes** (pHash + dHash) find *candidates* quickly. They are good at "same picture
///     re-saved" but unreliable for crops and edits, so on their own they only nominate pairs.
///  2. The **verifier** (`PairVerifier`) looks at the pixels: it slides the smaller picture
///     over the bigger one at several zoom levels with brightness/contrast normalised, so crops,
///     exposure edits and colour grades still match while unrelated photos do not.
///     Calibrated on real iPhone photos: same photo 0.09–0.30, different photos ≥ 0.53.
///  3. **Names / capture time** add independent evidence that counts as much as the pixels.
public struct MatchThresholds: Sendable {
    // --- Visually identical (hash level, fixed) -------------------------------------------
    public let identicalMaxAverageDistance: Double = 5
    public let identicalMaxSingleDistance: Int = 8
    public let identicalMaxPixelDifference: Double = 8
    public let identicalMaxCellDifference: Int = 16
    public let identicalMaxChromaDifference: Double = 10
    public let aspectRatioTolerance: Double = 0.01

    // --- Verifier ---------------------------------------------------------------------------
    /// Residual at or below this = the same photograph (re-saved, edited or cropped).
    public let sameShotMaxResidual: Double = 0.35
    /// Residual limit for look-alike neighbouring shots; follows the slider
    /// (strict 98 % → 0.45, loose 75 % → 0.64). Above it a pair is never grouped, however
    /// similar the hashes look: this is what stops unrelated photos appearing at low settings.
    public let neighborMaxResidual: Double

    // --- Candidates (hash level) ------------------------------------------------------------
    public let includeSimilar: Bool
    /// Average hash distance (of 64 bits) up to which a look-alike *neighbour* is considered.
    public let similarMaxAverageDistance: Double
    /// Pairs up to this distance are verified as possible edits even when the slider is strict.
    public let candidateMaxAverageDistance: Double
    public let similarSlack: Int = 4

    /// - Parameter minimumSimilarityPercent: slider value, 75…98.
    public init(minimumSimilarityPercent: Double, includeSimilar: Bool) {
        self.includeSimilar = includeSimilar
        let slider = min(98, max(75, minimumSimilarityPercent))
        let bits = max((100 - slider) / 100 * 64, 5)
        self.similarMaxAverageDistance = bits
        self.candidateMaxAverageDistance = max(bits, 8)
        self.neighborMaxResidual = 0.45 + (98 - slider) / 23 * 0.19
    }

    /// Hamming radius used to query the BK-tree for candidates (on pHash).
    var queryRadius: Int {
        Int(candidateMaxAverageDistance.rounded(.up)) + similarSlack
    }

    var neighborRadius: Int {
        Int(similarMaxAverageDistance.rounded(.up)) + similarSlack
    }
}

public struct ScanConfiguration: Sendable {
    public enum Mode: Sendable {
        case singleFolder(URL)
        case twoFolders(URL, URL)
    }

    public var mode: Mode
    /// Scan nested subfolders.
    public var recursive: Bool
    /// Slider (percent) for look-alike neighbouring shots.
    public var minimumSimilarityPercent: Double
    /// When false, look-alike neighbours are not reported (edited versions still are).
    public var includeSimilar: Bool
    public var includeHiddenFiles: Bool

    public init(mode: Mode,
                recursive: Bool = true,
                minimumSimilarityPercent: Double = 85,
                includeSimilar: Bool = true,
                includeHiddenFiles: Bool = false) {
        self.mode = mode
        self.recursive = recursive
        self.minimumSimilarityPercent = minimumSimilarityPercent
        self.includeSimilar = includeSimilar
        self.includeHiddenFiles = includeHiddenFiles
    }

    public var thresholds: MatchThresholds {
        MatchThresholds(minimumSimilarityPercent: minimumSimilarityPercent,
                        includeSimilar: includeSimilar)
    }

    /// In two-folder mode a group is only interesting if it spans both folders.
    public var requiresBothFolders: Bool {
        if case .twoFolders = mode { return true }
        return false
    }
}
