import Foundation

/// Decides which copy of a picture is the best one to keep.
///
/// Criteria, in priority order (the first one that differs decides):
///   1. more pixels (higher resolution),
///   2. better format (lossless TIFF/PNG > HEIC/HEIF > JPEG/WebP > BMP),
///   3. richer metadata (EXIF, GPS, camera make),
///   4. larger file (usually less compression),
///   5. older modification date (more likely the original),
///   6. path (only to make the order deterministic).
///
/// This is only ever a *suggestion*; nothing is selected for deletion without the user acting.
public enum QualityRanker {

    static func formatRank(_ format: String) -> Int {
        switch format.uppercased() {
        case "TIFF", "PNG": return 5
        case "HEIC", "HEIF": return 4
        case "JPEG", "WEBP": return 3
        case "BMP": return 2
        default: return 1
        }
    }

    /// > 0 if `a` is the better copy, < 0 if `b` is, 0 only if they are the same file.
    static func compare(_ a: ImageRecord, _ b: ImageRecord) -> Int {
        if a.pixelCount != b.pixelCount { return a.pixelCount > b.pixelCount ? 1 : -1 }
        let fa = formatRank(a.format), fb = formatRank(b.format)
        if fa != fb { return fa > fb ? 1 : -1 }
        if a.metadataScore != b.metadataScore { return a.metadataScore > b.metadataScore ? 1 : -1 }
        if a.fileSize != b.fileSize { return a.fileSize > b.fileSize ? 1 : -1 }
        if a.modified != b.modified { return a.modified < b.modified ? 1 : -1 }
        if a.id != b.id { return a.id < b.id ? 1 : -1 }
        return 0
    }

    /// Best first.
    public static func sorted(_ records: [ImageRecord]) -> [ImageRecord] {
        records.sorted { compare($0, $1) > 0 }
    }

    /// Explains why the first element of an already sorted array was chosen.
    public static func reason(sorted records: [ImageRecord]) -> String {
        guard records.count > 1 else { return "Only copy" }
        let best = records[0]
        let next = records[1]
        if best.pixelCount != next.pixelCount {
            return "Highest resolution (\(best.dimensionsText))"
        }
        if formatRank(best.format) != formatRank(next.format) {
            return "Better-quality format (\(best.format) instead of \(next.format))"
        }
        if best.metadataScore != next.metadataScore {
            return "Keeps more metadata (EXIF / location / camera)"
        }
        if best.fileSize != next.fileSize {
            return "Largest file, i.e. least compressed"
        }
        if best.modified != next.modified {
            return "Oldest copy, most likely the original"
        }
        return "Identical quality – first by path"
    }
}
