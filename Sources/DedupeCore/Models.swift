import Foundation

// MARK: - Folder role

/// Which folder an image came from. In single-folder mode every image is `.single`.
public enum FolderRole: String, Codable, Sendable, Hashable {
    case single
    case folderA
    case folderB

    public var displayName: String {
        switch self {
        case .single: return "Folder"
        case .folderA: return "Folder A"
        case .folderB: return "Folder B"
        }
    }

    /// Short badge text ("A" / "B"); empty in single-folder mode.
    public var badge: String {
        switch self {
        case .single: return ""
        case .folderA: return "A"
        case .folderB: return "B"
        }
    }
}

// MARK: - Classification

/// How an image relates to the other images of its group.
public enum MatchKind: Int, Codable, Sendable, Comparable, CaseIterable {
    /// Byte-for-byte identical (SHA-256 equal).
    case exactDuplicate = 0
    /// Different bytes, but the same picture (re-encoded, resized, converted format).
    case visuallyIdentical = 1
    /// The same photo in another version: edited (exposure / colour), cropped, re-exported,
    /// or linked by its file name (IMG_E1234 is the edited IMG_1234).
    case editedVersion = 2
    /// A look-alike shot of the same scene (neighbouring frame, burst photo).
    /// Never treated as a duplicate automatically.
    case similar = 3

    public static func < (lhs: MatchKind, rhs: MatchKind) -> Bool { lhs.rawValue < rhs.rawValue }

    public var title: String {
        switch self {
        case .exactDuplicate: return "Exact Duplicate"
        case .visuallyIdentical: return "Visually Identical"
        case .editedVersion: return "Edited / Cropped Version"
        case .similar: return "Similar Shot"
        }
    }
}

/// Why two images were linked. A link can rest on several kinds of evidence at once.
public enum Evidence: String, Codable, Sendable, Hashable, CaseIterable {
    case bytes = "Same bytes"
    case visual = "Visual"
    case name = "Name"
    case time = "Capture time"
}

/// Which side of an original / edited pair an image is (known from file names).
public enum VersionRole: String, Sendable, Hashable {
    case original
    case edited
}

// MARK: - Fingerprint

/// Compact, resolution-independent description of an image's content.
/// Computed once per file and cached on disk.
public struct Fingerprint: Hashable, Sendable {
    /// 64-bit DCT perceptual hash (robust against scaling, compression, mild colour changes).
    public let pHash: UInt64
    /// 64-bit difference hash (gradient direction; robust and sensitive to structure).
    public let dHash: UInt64
    /// 16×16 luminance thumbnail (256 bytes). Used to *verify* hash matches and to catch
    /// local edits that a 64-bit hash cannot see.
    public let signature: [UInt8]
    /// 4×4 grid of colour casts: 16 × (R−G) followed by 16 × (B−G). Catches B&W vs colour.
    public let chroma: [Int8]

    public init(pHash: UInt64, dHash: UInt64, signature: [UInt8], chroma: [Int8]) {
        self.pHash = pHash
        self.dHash = dHash
        self.signature = signature
        self.chroma = chroma
    }
}

// MARK: - Image record

/// Everything the app knows about one image file.
public struct ImageRecord: Identifiable, Hashable, Sendable {
    /// Resolved absolute path; unique per file.
    public let id: String
    public let url: URL
    public let role: FolderRole
    public let fileSize: Int64
    public let modified: Date
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// Display format derived from the *content* (e.g. "JPEG", "HEIC", "WebP").
    public let format: String
    /// 0…3: how many of EXIF / GPS / camera-make metadata blocks the file carries.
    public let metadataScore: Int
    /// SHA-256 hex digest. Only computed for files that share their byte size with another
    /// file (identical files always have identical sizes), so it can be nil.
    public let sha256: String?
    public let fingerprint: Fingerprint
    /// EXIF capture time (with sub-seconds when present). Edits and copies keep it.
    public let captureTime: Date?
    /// "make model" from the metadata, lower-cased.
    public let cameraModel: String?

    public init(id: String, url: URL, role: FolderRole, fileSize: Int64, modified: Date,
                pixelWidth: Int, pixelHeight: Int, format: String, metadataScore: Int,
                sha256: String?, fingerprint: Fingerprint,
                captureTime: Date? = nil, cameraModel: String? = nil) {
        self.id = id
        self.url = url
        self.role = role
        self.fileSize = fileSize
        self.modified = modified
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.format = format
        self.metadataScore = metadataScore
        self.sha256 = sha256
        self.fingerprint = fingerprint
        self.captureTime = captureTime
        self.cameraModel = cameraModel
    }

    public var fileName: String { url.lastPathComponent }
    public var folderPath: String { url.deletingLastPathComponent().path }
    public var pixelCount: Int { pixelWidth * pixelHeight }
    public var aspectRatio: Double { pixelHeight == 0 ? 1 : Double(pixelWidth) / Double(pixelHeight) }
    public var dimensionsText: String { "\(pixelWidth) × \(pixelHeight)" }
}

// MARK: - Groups

/// A verified connection between two images of a group.
public struct MemberLink: Hashable, Sendable {
    public let a: String
    public let b: String
    public let kind: MatchKind
    /// 0…100 (100 only for byte-identical files).
    public let similarity: Double
    public let evidence: Set<Evidence>
    /// Human-readable explanation, e.g. "IMG_E9518.HEIC is the edited version of IMG_9518.HEIC".
    public let note: String?
    /// The member that carries the edit (known from names), if any.
    public let editedID: String?
    /// The names say "same photo" but the pictures could not be matched; the user should check.
    public let nameOnly: Bool

    public init(a: String, b: String, kind: MatchKind, similarity: Double, evidence: Set<Evidence>,
                note: String?, editedID: String?, nameOnly: Bool) {
        self.a = a; self.b = b; self.kind = kind; self.similarity = similarity
        self.evidence = evidence; self.note = note; self.editedID = editedID; self.nameOnly = nameOnly
    }

    public func other(than id: String) -> String { a == id ? b : a }
    public func touches(_ id: String) -> Bool { a == id || b == id }
}

/// One image inside a duplicate group, described relative to the rest of the group
/// (through the strongest chain of links back to the reference image).
public struct GroupMember: Identifiable, Hashable, Sendable {
    public let image: ImageRecord
    /// Relationship to the neighbour it is linked through. Meaningless when `isReference`.
    public let kind: MatchKind
    /// 0…100 similarity to that neighbour.
    public let similarity: Double
    public let isReference: Bool
    /// If this file is byte-identical to another member (other than the reference), that
    /// member's id.
    public let exactCopyOfID: String?
    /// "Edited version of IMG_9518.HEIC", "Similar shot to …", …
    public let relation: String
    public let evidence: [Evidence]
    /// Original / edited, when the file names reveal it.
    public let role: VersionRole?
    public let nameOnly: Bool

    public var id: String { image.id }

    public init(image: ImageRecord, kind: MatchKind, similarity: Double, isReference: Bool,
                exactCopyOfID: String?, relation: String = "", evidence: [Evidence] = [],
                role: VersionRole? = nil, nameOnly: Bool = false) {
        self.image = image
        self.kind = kind
        self.similarity = similarity
        self.isReference = isReference
        self.exactCopyOfID = exactCopyOfID
        self.relation = relation
        self.evidence = evidence
        self.role = role
        self.nameOnly = nameOnly
    }
}

public struct DuplicateGroup: Identifiable, Sendable {
    public let id: UUID
    /// `members[0]` is always the reference (best quality); the rest are sorted best-first.
    public let members: [GroupMember]
    /// The loosest relationship found inside the group.
    public let kind: MatchKind
    /// Human-readable reason why `members[0]` is the reference.
    public let suggestionReason: String
    /// Every verified link between members (kept so a group can be re-split after deletions).
    public let links: [MemberLink]
    /// Members grouped by *shot*: images that are the same photograph (copies, re-saves, edits,
    /// crops) share a shot; look-alike neighbouring frames are different shots. Ids, best first.
    public let shots: [[String]]

    public init(id: UUID, members: [GroupMember], kind: MatchKind, suggestionReason: String,
                links: [MemberLink] = [], shots: [[String]] = []) {
        self.id = id
        self.members = members
        self.kind = kind
        self.suggestionReason = suggestionReason
        self.links = links
        self.shots = shots.isEmpty ? [members.map { $0.id }] : shots
    }

    public var reference: GroupMember { members[0] }
    public var suggestedKeepID: String { members[0].id }
    public var totalBytes: Int64 { members.reduce(0) { $0 + $1.image.fileSize } }
    /// Bytes that would be freed by deleting everything except the reference.
    public var redundantBytes: Int64 { totalBytes - reference.image.fileSize }
    public func member(withID id: String) -> GroupMember? { members.first { $0.id == id } }

    /// Edited versions and look-alikes need a human decision about which to keep.
    public var needsHumanChoice: Bool { kind >= .editedVersion }
    public var hasOriginalAndEditedRoles: Bool {
        members.contains { $0.role == .original } && members.contains { $0.role == .edited }
    }
}

// MARK: - Issues

/// A non-fatal problem (unreadable file, permission error, file vanished…).
public struct ScanIssue: Identifiable, Hashable, Sendable {
    public let id = UUID()
    public let path: String
    public let message: String

    public init(path: String, message: String) {
        self.path = path
        self.message = message
    }
}

public enum ScanError: LocalizedError {
    case unreadable(String)
    case invalidFolder(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let message): return message
        case .invalidFolder(let message): return message
        }
    }
}
