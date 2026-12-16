import Foundation

/// Remembers folders the user picked, as security-scoped bookmarks, so "Scan Again" from the
/// history works in a sandboxed build without asking for the folder again.
/// (In an unsandboxed build the bookmarks simply resolve to the same paths.)
final class BookmarkStore {
    private let key = "folderBookmarks.v1"

    private func load() -> [String: Data] {
        (UserDefaults.standard.dictionary(forKey: key) as? [String: Data]) ?? [:]
    }

    func save(_ url: URL) {
        guard let data = try? url.bookmarkData(options: [.withSecurityScope],
                                               includingResourceValuesForKeys: nil,
                                               relativeTo: nil) else { return }
        var all = load()
        all[url.path] = data
        // Keep the store small.
        if all.count > 40, let victim = all.keys.sorted().first { all.removeValue(forKey: victim) }
        UserDefaults.standard.set(all, forKey: key)
    }

    /// Resolves a stored bookmark. The caller must call `startAccessingSecurityScopedResource()`
    /// on the result before using it.
    func resolve(path: String) -> URL? {
        guard let data = load()[path] else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data,
                                 options: [.withSecurityScope],
                                 relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else { return nil }
        if stale { save(url) }
        return url
    }
}
