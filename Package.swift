// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PhotoDedupe",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "PhotoDedupe", targets: ["PhotoDedupe"])
    ],
    targets: [
        // Everything that is not UI: scanning, hashing, grouping, cache, trash.
        // Depends only on Apple frameworks (Foundation, ImageIO, CoreGraphics, CryptoKit).
        .target(name: "DedupeCore"),

        // The SwiftUI/AppKit application.
        .executableTarget(
            name: "PhotoDedupe",
            dependencies: ["DedupeCore"]
        ),

        .testTarget(
            name: "DedupeCoreTests",
            dependencies: ["DedupeCore"]
        ),
    ]
)
