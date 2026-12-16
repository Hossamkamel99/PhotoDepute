import Foundation
import ImageIO
import CoreGraphics

public enum ThumbnailService {

    /// Decodes a downsampled version of the image whose longest side is at most `maxPixelSize`.
    /// The full-resolution bitmap is never created, which keeps memory low for large photos.
    /// EXIF orientation is applied. Returns nil if the file cannot be decoded.
    public static func makeThumbnail(url: URL, maxPixelSize: Int) -> CGImage? {
        autoreleasepool { () -> CGImage? in
            let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
            guard let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions as CFDictionary) else {
                return nil
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
    }
}
