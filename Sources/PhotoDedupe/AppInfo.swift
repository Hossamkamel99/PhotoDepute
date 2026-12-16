import SwiftUI

enum ChangeKind {
    case new, improved, fixed, unchanged

    var title: String {
        switch self {
        case .new: return "New"
        case .improved: return "Improved"
        case .fixed: return "Fixed"
        case .unchanged: return "Unchanged"
        }
    }

    func color(_ p: Palette) -> Color {
        switch self {
        case .new: return p.keep
        case .improved: return p.info
        case .fixed: return p.warn
        case .unchanged: return p.textTertiary
        }
    }
}

struct ReleaseChange: Identifiable {
    let id = UUID()
    let kind: ChangeKind
    let text: String
}

struct Release: Identifiable {
    var id: String { version }
    let version: String
    let date: String
    let title: String
    let changes: [ReleaseChange]
}

enum AppInfo {
    static let version = "1.2"
    static let build = "3"

    /// Newest first. Keep CHANGELOG.md in sync when you add an entry.
    static let releases: [Release] = [
        Release(
            version: "1.2",
            date: "13 December 2026",
            title: "Smarter matching: names, crops, edits, and no more unrelated photos",
            changes: [
                ReleaseChange(kind: .new, text: "File names now count as much as the pictures. IMG_E9518 is recognised as the edited version of IMG_9518 (iPhone), and the same goes for copies and exports from Android, WhatsApp and cameras: “name (1)”, “name copy”, “name~2”, “name-Edit”, “name-Enhanced-NR”, same name in another format. Either the names or the pixels alone can link two photos."),
                ReleaseChange(kind: .new, text: "Crop- and edit-tolerant picture matching. Every candidate pair is now checked on the pixels by sliding the smaller picture over the bigger one, ignoring brightness, contrast and colour edits. Cropped versions (4:3 → 16:9), re-exposed and colour-graded copies are found without lowering the slider."),
                ReleaseChange(kind: .new, text: "Capture time from the photo metadata is used as extra evidence, and as a guard: a matching name on photos taken on different days (IMG_0001 on two devices) is not treated as the same photo."),
                ReleaseChange(kind: .new, text: "Each photo says why it is in its group: “IMG_E9518 is the edited version of IMG_9518”, with evidence chips (Name, Visual, Capture time, Same bytes), an Original / Edited tag, and a warning when only the name matched."),
                ReleaseChange(kind: .new, text: "New match type “Edited / Cropped Version”, a new “Edited” filter, and Keep Originals / Keep Edited buttons for groups where the names reveal which is which. There is no automatic suggestion for edited versions: that choice is yours."),
                ReleaseChange(kind: .fixed, text: "The same photo no longer ends up in two groups. Grouping is now transitive: a photo, its re-saves, its edits and its crops form one group, shown as one section per shot."),
                ReleaseChange(kind: .fixed, text: "Unrelated photos no longer appear when the slider is set low (75 %). Every match must pass the pixel check, whatever the hash similarity says."),
                ReleaseChange(kind: .improved, text: "The similarity slider now only decides how alike different neighbouring shots must be. Copies, edits and crops are always found. The scan has a new “Checking matches on the pixels” step, and the fingerprint cache is rebuilt once (it now stores capture time and camera)."),
                ReleaseChange(kind: .unchanged, text: "Review-before-delete, Trash-only deletion and every safety rule are exactly as before."),
            ]
        ),
        Release(
            version: "1.1",
            date: "6 December 2026",
            title: "New look, zoom, themes and the app icon",
            changes: [
                ReleaseChange(kind: .new, text: "App icon: the Photo Dedupe logo is now part of the app. It shows in the Dock, in the sidebar and on the dashboard, and in Finder when you install with build_app.sh / install.sh."),
                ReleaseChange(kind: .new, text: "Duplicate photos now wrap onto new rows (3 per row by default) instead of scrolling sideways, so groups with many copies are fully visible."),
                ReleaseChange(kind: .new, text: "Zoom: a zoom slider in Results changes how many photos fit per row (1–6). Also works with trackpad pinch and View ▸ Zoom In / Zoom Out / Actual Size (⌘+ ⌘− ⌘0). Inside a photo preview the same shortcuts zoom the picture itself."),
                ReleaseChange(kind: .new, text: "Appearance: choose System, Light or Dark in the sidebar or the View ▸ Appearance menu. The choice is remembered."),
                ReleaseChange(kind: .new, text: "Version History screen (this page) and a CHANGELOG.md file."),
                ReleaseChange(kind: .improved, text: "Complete visual redesign using layered depth: tone-on-tone surfaces that are lighter at the top, a soft light edge, three shadows of different sizes, recessed photo frames, raised buttons and a hover lift on cards."),
                ReleaseChange(kind: .improved, text: "Colourful palettes with no black or white: layered indigo in Dark mode, layered periwinkle in Light mode, with mint for KEEP and rose for DELETE."),
                ReleaseChange(kind: .improved, text: "install.sh builds, signs and installs the update into /Applications in one step."),
                ReleaseChange(kind: .unchanged, text: "Scanning, exact / visual detection, similarity thresholds, the review-before-delete flow, Trash-only deletion and all safety rules are exactly as in 1.0. Your scan history and fingerprint cache are kept."),
            ]
        ),
        Release(
            version: "1.0",
            date: "December 2026",
            title: "First release",
            changes: [
                ReleaseChange(kind: .new, text: "Scan a single folder (recursive, can be turned off) or compare Folder A with Folder B."),
                ReleaseChange(kind: .new, text: "Exact duplicates via SHA-256; visually identical and similar photos via perceptual hashing, with an adjustable similarity threshold. JPEG, PNG, HEIC, HEIF, TIFF, BMP and WebP."),
                ReleaseChange(kind: .new, text: "Results with thumbnails, file name, format, dimensions, size, location, modified date, similarity and classification; preview, zoom and side-by-side comparison."),
                ReleaseChange(kind: .new, text: "Manual KEEP / DELETE with a suggested keeper, live storage savings, review screen, confirmation dialog and moving files to the Trash only. A group can never lose its last copy by accident."),
                ReleaseChange(kind: .new, text: "Fingerprint cache, progress and cancel, scan history, drag and drop folders."),
            ]
        ),
    ]
}
