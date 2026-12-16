import SwiftUI
import AppKit

enum Branding {
    /// The complete icon (with the macOS margin and shadow). Used for the Dock.
    static let appIcon: NSImage? = {
        guard let data = Data(base64Encoded: AppIconData.base64PNG, options: .ignoreUnknownCharacters) else {
            return nil
        }
        return NSImage(data: data)
    }()

    /// Only the rounded-square body of the icon (no margin, no shadow), for use inside the UI.
    static let logo: NSImage? = {
        guard let icon = appIcon,
              let cgImage = icon.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        // The icon grid is 1024 px with an 824 px body inset by 100 px on every side.
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        let crop = CGRect(x: w * 100 / 1024, y: h * 100 / 1024,
                          width: w * 824 / 1024, height: h * 824 / 1024)
        guard let cropped = cgImage.cropping(to: crop) else { return icon }
        return NSImage(cgImage: cropped, size: NSSize(width: crop.width, height: crop.height))
    }()
}

/// The app logo as a view, with the same layered shadow language as the rest of the UI.
struct LogoView: View {
    @Environment(\.palette) private var p
    var size: CGFloat = 40

    var body: some View {
        Group {
            if let logo = Branding.logo {
                Image(nsImage: logo)
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "photo.stack.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.15)
                    .foregroundStyle(p.accent)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: p.shadow.opacity(0.35), radius: 1, x: 0, y: 1)
        .shadow(color: p.shadow.opacity(0.28), radius: size * 0.10, x: 0, y: size * 0.06)
        .shadow(color: p.shadow.opacity(0.20), radius: size * 0.30, x: 0, y: size * 0.16)
    }
}
