import Foundation

/// Evidence from file names. Mirrors `Tools/name_prototype.py`.
///
/// The logic is pattern-based rather than a fixed list, because a library mixes iPhone, Android and
/// camera files. It strips edit/copy markers and compares what is left:
///
///   IMG_E9518.HEIC      ↔ IMG_9518.HEIC          (Apple: E = edited version)
///   PXL_2024…789~2.jpg  ↔ PXL_2024…789.jpg       (Pixel duplicate)
///   IMG_…_123456 (1).jpg ↔ IMG_…_123456.jpg      (copy)
///   DSC_0123-Edit.jpg   ↔ DSC_0123.jpg           (Lightroom export)
///   DSC_0123.NEF-style pairs with another extension (same name, different format)
///
/// Consecutive numbers (IMG_9517 / IMG_9518) are *not* a link: those are different shots.
public struct NameKey: Sendable, Hashable {
    /// Lower-cased name without extension.
    public let base: String
    public let ext: String
    /// `base` without edit / copy markers: the part that identifies the photo.
    public let stem: String
    public let markers: [String]

    /// Markers that mean "this file was edited" (as opposed to merely copied).
    public var isEdited: Bool { markers.contains { $0 != "copy" } }
}

public struct NameLink: Sendable, Hashable {
    public enum Strength: Sendable { case strong, medium }
    public let strength: Strength
    public let reason: String
    /// id of the file that carries the edit marker, when one side clearly does.
    public let editedID: String?
}

public enum NameMatcher {

    private static let editWords =
        "(?:edit|edited|enhanced(?:[\\s_\\-]nr)?|nr|hdr|pano|crop|cropped|final|retouched|retouch|export|exported|resized|compressed|small|large|web|copy)"

    public static func key(for fileName: String) -> NameKey {
        let ns = fileName as NSString
        let ext = ns.pathExtension.lowercased()
        let base = ns.deletingPathExtension.lowercased().trimmingCharacters(in: .whitespaces)
        var stem = base
        var markers: [String] = []

        /// Removes a trailing pattern; returns true if something was removed.
        func strip(_ pattern: String, label: String? = nil, needsIDBefore: Bool = false) -> Bool {
            guard let range = stem.range(of: pattern, options: .regularExpression) else { return false }
            let remaining = String(stem[..<range.lowerBound])
            if needsIDBefore && remaining.range(of: "\\d{4,}", options: .regularExpression) == nil { return false }
            let removed = String(stem[range]).trimmingCharacters(in: CharacterSet(charactersIn: " _-"))
            stem = remaining
            markers.append(label ?? removed)
            return true
        }

        /// Apple: IMG_E1234 is the edited version of IMG_1234.
        func stripAppleEditMarker() {
            guard !markers.contains("iOS edit") else { return }
            for separator in ["_", "-"] {
                let prefix = "img\(separator)e"
                if stem.hasPrefix(prefix) {
                    let digits = stem.dropFirst(prefix.count)
                    if digits.count >= 3 && digits.allSatisfy({ $0.isNumber }) {
                        stem = "img\(separator)\(digits)"
                        markers.append("iOS edit")
                        return
                    }
                }
            }
        }

        stripAppleEditMarker()
        for _ in 0..<5 {
            var changed = false
            changed = strip("\\s*\\(\\d{1,3}\\)$", label: "copy") || changed
            changed = strip("[\\s_\\-]*copy(?:[\\s_\\-]*\\d+)?$", label: "copy") || changed
            changed = strip("[\\s_\\-]+" + editWords + "$") || changed
            changed = strip("~\\d+$", label: "copy") || changed
            changed = strip("[\\-_ ]\\d{1,2}$", label: "copy", needsIDBefore: true) || changed
            if !changed { break }
        }
        stripAppleEditMarker()          // IMG_E1234 (1)

        stem = stem.trimmingCharacters(in: CharacterSet(charactersIn: " _-"))
        return NameKey(base: base, ext: ext, stem: stem, markers: markers)
    }

    private static func hasIdentifier(_ stem: String) -> Bool {
        stem.range(of: "\\d{3,}", options: .regularExpression) != nil || stem.count >= 8
    }

    private static func folder(of record: ImageRecord) -> String {
        record.url.deletingLastPathComponent().standardizedFileURL.path
    }

    /// Do the file names of `a` and `b` say that they are the same photo?
    /// - strong: same folder, or the capture times agree.
    /// - medium: different folders and nothing else to confirm it (needs visual support).
    public static func link(_ a: ImageRecord, _ b: ImageRecord) -> NameLink? {
        let ka = key(for: a.fileName)
        let kb = key(for: b.fileName)
        guard !ka.stem.isEmpty, ka.stem == kb.stem else { return nil }

        let sameFolder = folder(of: a) == folder(of: b)
        let markersDiffer = ka.markers != kb.markers
        if ka.base == kb.base && ka.ext == kb.ext && sameFolder { return nil }
        // A plain word ("beach") only counts when a copy / edit marker tells the files apart.
        if !hasIdentifier(ka.stem) && !(sameFolder && markersDiffer) { return nil }

        // Collision guard: the same name on photos taken on different days is a coincidence
        // (IMG_0001 exists on every phone and camera).
        var sameMoment = false
        if let ta = a.captureTime, let tb = b.captureTime {
            let delta = abs(ta.timeIntervalSince(tb))
            if delta > 86_400 { return nil }
            sameMoment = delta <= 2
        }
        let strength: NameLink.Strength = (sameFolder || sameMoment) ? .strong : .medium

        // Who carries the edit?
        var editedID: String?
        if ka.isEdited != kb.isEdited { editedID = ka.isEdited ? a.id : b.id }

        let reason: String
        if let editedID, (ka.markers + kb.markers).contains("iOS edit") {
            let edited = editedID == a.id ? a : b
            let original = editedID == a.id ? b : a
            reason = "\(edited.fileName) is the edited version of \(original.fileName)"
        } else if markersDiffer {
            let label = (ka.markers + kb.markers).first(where: { $0 != "copy" }) ?? "copy"
            reason = "Same name apart from “\(label)”"
        } else if ka.ext != kb.ext {
            reason = "Same name, different format"
        } else {
            reason = "Same file name in another folder"
        }
        return NameLink(strength: strength, reason: reason, editedID: editedID)
    }
}
