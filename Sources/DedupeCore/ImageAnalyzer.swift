import Foundation
import ImageIO
import CoreGraphics
import UniformTypeIdentifiers

public struct ImageAnalysis: Sendable {
    public let width: Int
    public let height: Int
    public let format: String
    public let metadataScore: Int
    public let fingerprint: Fingerprint
    public let captureTime: Date?
    public let cameraModel: String?
}

/// Reads one image file with ImageIO and produces its metadata and fingerprint.
///
/// Memory behaviour: the full-resolution bitmap is never requested. ImageIO's thumbnail API
/// decodes straight to a ≤128 px image (JPEG uses DCT-domain downscaling), so scanning
/// thousands of 48-megapixel photos stays flat in memory.
public enum ImageAnalyzer {

    /// Longest side (pixels) of the decode used for hashing.
    static let hashThumbnailSize = 128
    /// Side of the square RGB render the fingerprint is computed from.
    static let renderSide = 64

    public static func analyze(url: URL) throws -> ImageAnalysis {
        // autoreleasepool keeps ImageIO's temporary Objective-C objects from piling up
        // when thousands of files are processed in a row.
        try autoreleasepool {
            try analyzeInternal(url: url)
        }
    }

    private static func analyzeInternal(url: URL) throws -> ImageAnalysis {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary),
              CGImageSourceGetCount(source) > 0 else {
            throw ScanError.unreadable("Not a readable image file")
        }

        let properties = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        guard var width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              var height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0 else {
            throw ScanError.unreadable("Image dimensions are unavailable")
        }

        // EXIF orientations 5…8 are rotated by 90°, so width and height swap for display.
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        if (5...8).contains(orientation) { swap(&width, &height) }

        // Thumbnail "from image always" (never the possibly stale embedded preview),
        // with the EXIF orientation applied so rotated copies hash identically.
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: hashThumbnailSize,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) else {
            throw ScanError.unreadable("Could not decode image (corrupted?)")
        }
        let status = CGImageSourceGetStatusAtIndex(source, 0)
        if status == .statusInvalidData || status == .statusUnexpectedEOF || status == .statusUnknownType {
            throw ScanError.unreadable("Image data is corrupted or truncated")
        }

        guard let rgba = renderRGBA(thumbnail, side: renderSide) else {
            throw ScanError.unreadable("Could not render image for comparison")
        }

        return ImageAnalysis(width: width,
                             height: height,
                             format: formatName(for: source, url: url),
                             metadataScore: metadataScore(properties),
                             fingerprint: PerceptualHash.fingerprint(rgba64: rgba),
                             captureTime: captureTime(properties),
                             cameraModel: cameraModel(properties))
    }

    // MARK: - Helpers

    /// Draws the image, squashed to `side`×`side`, into an sRGB RGBA buffer on a white
    /// background (so transparent PNGs behave deterministically).
    /// Rendering everything through one colour space keeps PNG/JPEG/HEIC copies comparable.
    static func renderRGBA(_ image: CGImage, side: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress,
                                          width: side,
                                          height: side,
                                          bitsPerComponent: 8,
                                          bytesPerRow: side * 4,
                                          space: colorSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            let rect = CGRect(x: 0, y: 0, width: side, height: side)
            context.interpolationQuality = .high
            context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
            context.fill(rect)
            context.draw(image, in: rect)
            return true
        }
        return drawn ? pixels : nil
    }

    /// Format name derived from the file *content* (a PNG renamed to .jpg is reported as PNG).
    static func formatName(for source: CGImageSource, url: URL) -> String {
        if let identifier = CGImageSourceGetType(source) {
            let id = identifier as String
            if let type = UTType(id), let ext = type.preferredFilenameExtension {
                return prettyFormat(ext)
            }
        }
        return prettyFormat(url.pathExtension)
    }

    static func prettyFormat(_ ext: String) -> String {
        switch ext.lowercased() {
        case "jpg", "jpeg", "jpe": return "JPEG"
        case "png": return "PNG"
        case "heic": return "HEIC"
        case "heif": return "HEIF"
        case "tif", "tiff": return "TIFF"
        case "bmp": return "BMP"
        case "webp": return "WebP"
        default: return ext.uppercased()
        }
    }

    private static let exifDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)       // EXIF times have no zone: compare them as written
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f
    }()

    /// EXIF "date taken" (plus sub-seconds). Edited copies and re-exports normally keep it,
    /// which makes it independent evidence that two files are the same shot.
    static func captureTime(_ properties: [CFString: Any]) -> Date? {
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        guard let raw = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String)
                ?? (tiff?[kCGImagePropertyTIFFDateTime] as? String),
              let base = exifDateFormatter.date(from: raw) else { return nil }
        var seconds = base.timeIntervalSince1970
        if let sub = exif?[kCGImagePropertyExifSubsecTimeOriginal] as? String,
           let fraction = Double("0." + sub.trimmingCharacters(in: .whitespaces)) {
            seconds += fraction
        }
        return Date(timeIntervalSince1970: seconds)
    }

    static func cameraModel(_ properties: [CFString: Any]) -> String? {
        guard let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] else { return nil }
        let make = (tiff[kCGImagePropertyTIFFMake] as? String) ?? ""
        let model = (tiff[kCGImagePropertyTIFFModel] as? String) ?? ""
        let combined = "\(make) \(model)".trimmingCharacters(in: .whitespaces).lowercased()
        return combined.isEmpty ? nil : combined
    }

    /// Rough "richness of metadata" score used as a tie-breaker when suggesting which copy to keep.
    static func metadataScore(_ properties: [CFString: Any]) -> Int {
        var score = 0
        if properties[kCGImagePropertyExifDictionary] != nil { score += 1 }
        if properties[kCGImagePropertyGPSDictionary] != nil { score += 1 }
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any],
           tiff[kCGImagePropertyTIFFMake] != nil {
            score += 1
        }
        return score
    }
}
