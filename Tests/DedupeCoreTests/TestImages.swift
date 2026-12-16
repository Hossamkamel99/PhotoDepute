import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Deterministic pseudo-random numbers so generated test images are reproducible.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum TestImages {

    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func randomColor(_ rng: inout SplitMix64) -> CGColor {
        CGColor(red: CGFloat(Double.random(in: 0.1...0.95, using: &rng)),
                green: CGFloat(Double.random(in: 0.1...0.95, using: &rng)),
                blue: CGFloat(Double.random(in: 0.1...0.95, using: &rng)),
                alpha: 1)
    }

    private static func makeContext(width: Int, height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    /// A synthetic "photo": gradient background plus random coloured shapes.
    /// Different seeds give clearly different pictures; the same seed always gives the same one.
    /// - Parameter extraObject: paints a large red ellipse in the middle, simulating an edited copy.
    static func make(seed: UInt64, width: Int = 800, height: Int = 600, extraObject: Bool = false) -> CGImage {
        var rng = SplitMix64(state: seed)
        let ctx = makeContext(width: width, height: height)
        let w = Double(width), h = Double(height)

        let gradient = CGGradient(colorsSpace: sRGB,
                                  colors: [randomColor(&rng), randomColor(&rng)] as CFArray,
                                  locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: w * 0.4, y: h), options: [])

        for _ in 0..<14 {
            let shapeW = Double.random(in: 0.08...0.30, using: &rng) * w
            let shapeH = Double.random(in: 0.08...0.30, using: &rng) * h
            let x = Double.random(in: 0...(w - shapeW), using: &rng)
            let y = Double.random(in: 0...(h - shapeH), using: &rng)
            ctx.setFillColor(randomColor(&rng))
            let rect = CGRect(x: x, y: y, width: shapeW, height: shapeH)
            if Bool.random(using: &rng) { ctx.fillEllipse(in: rect) } else { ctx.fill(rect) }
        }

        if extraObject {
            ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: w * 0.375, y: h * 0.30, width: w * 0.25, height: h * 0.40))
        }
        return ctx.makeImage()!
    }

    static func resized(_ image: CGImage, width: Int, height: Int) -> CGImage {
        let ctx = makeContext(width: width, height: height)
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    @discardableResult
    static func write(_ image: CGImage, to url: URL, type: UTType, quality: Double? = nil) throws -> URL {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw NSError(domain: "TestImages", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot create \(type.identifier) destination"])
        }
        var properties: [CFString: Any] = [:]
        if let quality { properties[kCGImageDestinationLossyCompressionQuality] = quality }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw NSError(domain: "TestImages", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Cannot write \(url.lastPathComponent)"])
        }
        return url
    }
}
