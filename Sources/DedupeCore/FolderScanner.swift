import Foundation

/// A candidate image file found on disk (not yet decoded).
public struct FileEntry: Sendable {
    /// Fully resolved path; used as the unique id of the file.
    public let id: String
    public let url: URL
    public let role: FolderRole
    public let size: Int64
    public let modified: Date
}

public enum FolderScanner {

    /// File extensions we hand to ImageIO. (WebP decoding needs macOS 11+.)
    public static let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "bmp", "webp",
    ]

    /// Lists supported image files in `folder`.
    ///
    /// - Symbolic links are skipped (they would otherwise be reported as "duplicates" of their targets).
    /// - Package directories (e.g. `.photoslibrary`) are not entered.
    /// - Errors (permission denied, unreadable sub-folder…) are collected, never thrown.
    ///
    /// This is synchronous on purpose (`FileManager.DirectoryEnumerator` is not async-friendly);
    /// callers run it off the main thread and pass a cancellation probe.
    public static func enumerate(folder: URL,
                                 role: FolderRole,
                                 recursive: Bool,
                                 includeHidden: Bool,
                                 isCancelled: () -> Bool) -> (entries: [FileEntry], issues: [ScanIssue]) {
        let keys: [URLResourceKey] = [
            .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey,
        ]
        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !recursive { options.insert(.skipsSubdirectoryDescendants) }
        if !includeHidden { options.insert(.skipsHiddenFiles) }

        var issues: [ScanIssue] = []
        var entries: [FileEntry] = []

        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: options,
            errorHandler: { url, error in
                issues.append(ScanIssue(path: url.path, message: error.localizedDescription))
                return true   // keep going
            }
        ) else {
            issues.append(ScanIssue(path: folder.path, message: "Folder cannot be read"))
            return (entries, issues)
        }

        let wanted = Set(keys)
        while let object = enumerator.nextObject() {
            if isCancelled() { break }
            guard let url = object as? URL else { continue }
            guard supportedExtensions.contains(url.pathExtension.lowercased()) else { continue }
            guard let values = try? url.resourceValues(forKeys: wanted) else {
                issues.append(ScanIssue(path: url.path, message: "File attributes are unavailable"))
                continue
            }
            if values.isSymbolicLink == true { continue }
            guard values.isRegularFile == true else { continue }

            entries.append(FileEntry(
                id: url.resolvingSymlinksInPath().path,
                url: url,
                role: role,
                size: Int64(values.fileSize ?? 0),
                modified: values.contentModificationDate ?? .distantPast
            ))
        }
        return (entries, issues)
    }
}
