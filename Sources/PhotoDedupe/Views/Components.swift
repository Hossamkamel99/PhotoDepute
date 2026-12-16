import SwiftUI
import AppKit
import DedupeCore

// MARK: - Formatting

enum Fmt {
    /// Finder-style decimal sizes ("3.2 MB"), so numbers match what Finder shows.
    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    /// "+1.2 MB" / "−340 KB" / "same size".
    static func signedBytes(_ value: Int64) -> String {
        if value == 0 { return "same size" }
        return (value > 0 ? "+" : "−") + bytes(abs(value))
    }

    static func date(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }

    static func percent(_ value: Double) -> String {
        String(format: "%.1f%%", value)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        if seconds < 1 { return "under a second" }
        if seconds < 60 { return String(format: "%.0f s", seconds) }
        return String(format: "%d min %02d s", Int(seconds) / 60, Int(seconds) % 60)
    }

    static func count(_ value: Int, _ noun: String) -> String {
        "\(value.formatted()) \(noun)\(value == 1 ? "" : "s")"
    }
}

// MARK: - Classification colours

extension MatchKind {
    func tint(_ p: Palette) -> Color {
        switch self {
        case .exactDuplicate: return p.keep
        case .visuallyIdentical: return p.info
        case .editedVersion: return p.violet
        case .similar: return p.warn
        }
    }

    var symbol: String {
        switch self {
        case .exactDuplicate: return "equal.circle.fill"
        case .visuallyIdentical: return "eye.circle.fill"
        case .editedVersion: return "slider.horizontal.3"
        case .similar: return "questionmark.circle.fill"
        }
    }

    var explanation: String {
        switch self {
        case .exactDuplicate:
            return "Byte-for-byte identical files (same SHA-256)."
        case .visuallyIdentical:
            return "The same picture saved differently – another resolution, format or compression level."
        case .editedVersion:
            return "The same photo in another version: edited (exposure / colour), cropped, re-exported, or linked by its file name (IMG_E1234 is the edit of IMG_1234). Choose which version to keep."
        case .similar:
            return "A look-alike shot of the same scene (neighbouring frame, burst photo). Not a copy – compare before deleting."
        }
    }
}

// MARK: - Building blocks

struct Badge: View {
    @Environment(\.palette) private var p
    let text: String
    var color: Color?
    var systemImage: String?

    var body: some View {
        let c = color ?? p.textSecondary
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .foregroundStyle(c)
        .background(Capsule().fill(c.opacity(p.isDark ? 0.20 : 0.16)))
        .overlay(Capsule().strokeBorder(c.opacity(0.35), lineWidth: 0.5))
    }
}

struct KindBadge: View {
    @Environment(\.palette) private var p
    let kind: MatchKind

    var body: some View {
        Badge(text: kind.title, color: kind.tint(p), systemImage: kind.symbol)
            .help(kind.explanation)
    }
}

struct StatCard: View {
    @Environment(\.palette) private var p
    let title: String
    let value: String
    var detail: String?
    let systemImage: String
    var tint: KeyPath<Palette, Color> = \.accent

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2.weight(.semibold))
                .foregroundStyle(p[keyPath: tint])
                .frame(width: 46, height: 46)
                .recessed(radius: 13)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).tone(\.textSecondary)
                Text(value)
                    .font(.system(.title, design: .rounded).weight(.bold))
                    .monospacedDigit()
                if let detail {
                    Text(detail).font(.caption).tone(\.textTertiary)
                }
            }
            Spacer(minLength: 0)
        }
        .cardStyle(lifts: true)
    }
}

// MARK: - Thumbnails

/// In-memory cache of decoded thumbnails; evicts under memory pressure.
final class ThumbnailCache: @unchecked Sendable {
    static let shared = ThumbnailCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.totalCostLimit = 400 * 1024 * 1024   // bytes of decoded pixels
        cache.countLimit = 600
    }

    func image(for url: URL, maxPixel: Int) async -> NSImage? {
        let key = "\(url.path)#\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }

        let decoded: NSImage? = await Task.detached(priority: .utility) { () -> NSImage? in
            guard let cg = ThumbnailService.makeThumbnail(url: url, maxPixelSize: maxPixel) else { return nil }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }.value

        if let decoded, let cg = decoded.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            cache.setObject(decoded, forKey: key, cost: cg.width * cg.height * 4)
        }
        return decoded
    }
}

struct ThumbnailView: View {
    @Environment(\.palette) private var p
    let url: URL
    var maxPixel: Int = 560
    var contentMode: ContentMode = .fit

    @State private var image: NSImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(p.textTertiary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .task(id: "\(url.path)#\(maxPixel)") {
            image = nil
            failed = false
            let loaded = await ThumbnailCache.shared.image(for: url, maxPixel: maxPixel)
            if let loaded { image = loaded } else { failed = true }
        }
    }
}
