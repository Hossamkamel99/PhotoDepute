import Foundation

/// What the cache remembers about a file.
struct CachedInfo: Sendable {
    var width: Int
    var height: Int
    var format: String
    var metadataScore: Int
    var fingerprint: Fingerprint
    var sha256: String?
    var captureTime: Date?
    var cameraModel: String?
}

/// On-disk cache of fingerprints. An entry is valid only while the file's size and modification
/// date are unchanged, so edited or replaced files are re-analysed automatically.
///
/// Stored as a binary property list in the app's Caches directory (safe to delete at any time).
public actor FingerprintCache {

    struct Entry: Codable {
        var size: Int64
        var mtime: Double
        var width: Int
        var height: Int
        var format: String
        var metadataScore: Int
        // UInt64 hashes are stored as their Int64 bit pattern because plist integers are signed.
        var pHashBits: Int64
        var dHashBits: Int64
        var signature: Data
        var chroma: Data
        var sha256: String?
        var captureTime: Double?
        var cameraModel: String?
        var lastUsed: Double
    }

    private var entries: [String: Entry]
    private let fileURL: URL
    private var dirty = false

    /// Entries not used for this long are dropped when saving.
    private static let maxAge: TimeInterval = 120 * 24 * 3600

    public init(directory: URL? = nil) {
        let base = directory ?? FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhotoDedupe", isDirectory: true)
        let file = base.appendingPathComponent("fingerprints-v3.plist")
        self.fileURL = file
        self.entries = FingerprintCache.load(from: file)
    }

    public var count: Int { entries.count }

    // MARK: Lookup / store

    func lookup(path: String, size: Int64, modified: Date) -> CachedInfo? {
        guard var entry = entries[path],
              entry.size == size,
              abs(entry.mtime - modified.timeIntervalSince1970) < 0.001,
              entry.signature.count == 256,
              entry.chroma.count == 32 else {
            return nil
        }
        entry.lastUsed = Date().timeIntervalSince1970
        entries[path] = entry          // refreshed lazily; persisted with the next real change

        let fingerprint = Fingerprint(
            pHash: UInt64(bitPattern: entry.pHashBits),
            dHash: UInt64(bitPattern: entry.dHashBits),
            signature: [UInt8](entry.signature),
            chroma: entry.chroma.map { Int8(bitPattern: $0) }
        )
        return CachedInfo(width: entry.width, height: entry.height, format: entry.format,
                          metadataScore: entry.metadataScore, fingerprint: fingerprint,
                          sha256: entry.sha256,
                          captureTime: entry.captureTime.map { Date(timeIntervalSince1970: $0) },
                          cameraModel: entry.cameraModel)
    }

    func store(path: String, size: Int64, modified: Date, info: CachedInfo) {
        entries[path] = Entry(
            size: size,
            mtime: modified.timeIntervalSince1970,
            width: info.width,
            height: info.height,
            format: info.format,
            metadataScore: info.metadataScore,
            pHashBits: Int64(bitPattern: info.fingerprint.pHash),
            dHashBits: Int64(bitPattern: info.fingerprint.dHash),
            signature: Data(info.fingerprint.signature),
            chroma: Data(info.fingerprint.chroma.map { UInt8(bitPattern: $0) }),
            sha256: info.sha256,
            captureTime: info.captureTime?.timeIntervalSince1970,
            cameraModel: info.cameraModel,
            lastUsed: Date().timeIntervalSince1970
        )
        dirty = true
    }

    // MARK: Persistence

    /// Writes the cache if anything changed. Called at the end of every scan, including cancelled
    /// ones, so an interrupted scan resumes where it stopped.
    public func save() {
        guard dirty else { return }
        let cutoff = Date().timeIntervalSince1970 - FingerprintCache.maxAge
        entries = entries.filter { $0.value.lastUsed >= cutoff }

        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            let data = try encoder.encode(entries)
            try data.write(to: fileURL, options: .atomic)
            dirty = false
        } catch {
            // The cache is an optimisation only; failing to write it must never break a scan.
        }
    }

    public func clear() {
        entries.removeAll()
        dirty = false
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Size of the cache file on disk, for display in the UI.
    public func diskSize() -> Int64 {
        let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return Int64(size)
    }

    private static func load(from url: URL) -> [String: Entry] {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? PropertyListDecoder().decode([String: Entry].self, from: data) else {
            return [:]
        }
        return decoded
    }
}
