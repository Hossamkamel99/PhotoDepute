import Foundation

public struct ScanProgress: Sendable {
    public enum Phase: Sendable {
        case discovering, analyzing, grouping, verifying
    }

    public var phase: Phase
    public var processed: Int
    public var total: Int
    public var currentFile: String
    public var cacheHits: Int
    public var skipped: Int

    public init(phase: Phase = .discovering, processed: Int = 0, total: Int = 0,
                currentFile: String = "", cacheHits: Int = 0, skipped: Int = 0) {
        self.phase = phase
        self.processed = processed
        self.total = total
        self.currentFile = currentFile
        self.cacheHits = cacheHits
        self.skipped = skipped
    }

    public var fraction: Double { total == 0 ? 0 : Double(processed) / Double(total) }
}

public struct ScanResult: Sendable {
    public var groups: [DuplicateGroup]
    /// Images that were successfully analysed.
    public var imagesScanned: Int
    public var bytesScanned: Int64
    public var issues: [ScanIssue]
    public var duration: TimeInterval
    public var cacheHits: Int
}

/// Runs a scan: find files → fingerprint them (in parallel, using the cache) → group.
///
/// Cancellation: cancel the `Task` that is awaiting `run`. The engine stops promptly, saves the
/// fingerprints computed so far (so a re-run is fast) and throws `CancellationError`.
public final class ScanEngine: Sendable {
    private let cache: FingerprintCache

    public init(cache: FingerprintCache) {
        self.cache = cache
    }

    private enum Outcome: Sendable {
        case record(ImageRecord, cacheHit: Bool)
        case failed(ScanIssue)
        case cancelled
    }

    public func run(configuration: ScanConfiguration,
                    progress: @escaping @Sendable (ScanProgress) -> Void) async throws -> ScanResult {
        let started = Date()
        var state = ScanProgress(phase: .discovering)
        progress(state)

        do {
            // ── 1. Discover files ───────────────────────────────────────────────────
            let roots: [(url: URL, role: FolderRole)]
            switch configuration.mode {
            case .singleFolder(let url):
                roots = [(url, .single)]
            case .twoFolders(let a, let b):
                roots = [(a, .folderA), (b, .folderB)]
            }
            try Self.validate(roots: roots.map { $0.url })

            var entries: [FileEntry] = []
            var issues: [ScanIssue] = []
            var seen = Set<String>()
            for root in roots {
                let found = FolderScanner.enumerate(
                    folder: root.url, role: root.role,
                    recursive: configuration.recursive,
                    includeHidden: configuration.includeHiddenFiles,
                    isCancelled: { Task.isCancelled }
                )
                try Task.checkCancellation()
                issues.append(contentsOf: found.issues)
                for entry in found.entries where seen.insert(entry.id).inserted {
                    entries.append(entry)       // a file reachable from both roots counts once
                }
            }
            if roots.count == 2, Self.overlaps(roots[0].url, roots[1].url) {
                issues.append(ScanIssue(path: roots[1].url.path,
                                        message: "The two folders overlap; shared files are counted once, under Folder A."))
            }

            // Only files whose byte size occurs more than once can be exact duplicates, so only
            // those need a SHA-256 (reading every byte of every photo would be wasteful).
            let sizeCounts: [Int64: Int] = entries.reduce(into: [:]) { counts, entry in
                counts[entry.size, default: 0] += 1
            }

            // ── 2. Analyse in parallel with bounded concurrency ──────────────────────
            state.phase = .analyzing
            state.total = entries.count
            progress(state)

            var records: [ImageRecord] = []
            records.reserveCapacity(entries.count)
            let maxConcurrent = max(2, ProcessInfo.processInfo.activeProcessorCount)
            var lastReport = Date.distantPast

            try await withThrowingTaskGroup(of: Outcome.self, returning: Void.self) { group in
                var next = 0

                func launch(_ entry: FileEntry, in group: inout ThrowingTaskGroup<Outcome, Error>) {
                    let needsSHA = (sizeCounts[entry.size] ?? 0) > 1
                    group.addTask { [self] in
                        await self.process(entry, needsSHA: needsSHA)
                    }
                }

                while next < min(maxConcurrent, entries.count) {
                    launch(entries[next], in: &group)
                    next += 1
                }

                while let outcome = try await group.next() {
                    try Task.checkCancellation()
                    state.processed += 1
                    switch outcome {
                    case .record(let record, let hit):
                        records.append(record)
                        if hit { state.cacheHits += 1 }
                        state.currentFile = record.fileName
                    case .failed(let issue):
                        issues.append(issue)
                        state.skipped += 1
                        state.currentFile = (issue.path as NSString).lastPathComponent
                    case .cancelled:
                        throw CancellationError()
                    }
                    if next < entries.count {
                        launch(entries[next], in: &group)
                        next += 1
                    }
                    // Throttle UI updates to ~20 per second.
                    let now = Date()
                    if now.timeIntervalSince(lastReport) > 0.05 || state.processed == state.total {
                        lastReport = now
                        progress(state)
                    }
                }
            }
            try Task.checkCancellation()

            // ── 3. Nominate candidate pairs: bytes, hashes, names, capture time ────────
            state.phase = .grouping
            state.processed = 0
            state.total = 0
            progress(state)
            let thresholds = configuration.thresholds
            let found = CandidateFinder.find(records: records, thresholds: thresholds,
                                             isCancelled: { Task.isCancelled })
            try Task.checkCancellation()
            let pairs = found.pairs
            if found.truncated {
                issues.append(ScanIssue(path: "", message: "Very many look-alike pairs were found; only the most likely ones were checked."))
            }

            // ── 4. Verify candidates on the pixels (crop- and edit-tolerant) ───────────
            let toVerify = pairs.indices.filter { pairs[$0].needsVerification }
            state.phase = .verifying
            state.processed = 0
            state.total = toVerify.count
            progress(state)

            var residuals: [Int: Double] = [:]
            if !toVerify.isEmpty {
                let store = PatchStore()
                try await withThrowingTaskGroup(of: (Int, Double?).self, returning: Void.self) { group in
                    var next = 0

                    func launch(_ slot: Int, in group: inout ThrowingTaskGroup<(Int, Double?), Error>) {
                        let n = toVerify[slot]
                        let a = records[pairs[n].i]
                        let b = records[pairs[n].j]
                        group.addTask {
                            if Task.isCancelled { return (n, nil) }
                            guard let pa = store.patch(for: a), let pb = store.patch(for: b) else { return (n, nil) }
                            return (n, PairVerifier.residual(pa, pb))
                        }
                    }

                    while next < min(maxConcurrent, toVerify.count) {
                        launch(next, in: &group)
                        next += 1
                    }
                    var lastVerifyReport = Date.distantPast
                    while let (n, residual) = try await group.next() {
                        try Task.checkCancellation()
                        state.processed += 1
                        if let residual { residuals[n] = residual }
                        if next < toVerify.count {
                            launch(next, in: &group)
                            next += 1
                        }
                        let now = Date()
                        if now.timeIntervalSince(lastVerifyReport) > 0.05 || state.processed == state.total {
                            lastVerifyReport = now
                            progress(state)
                        }
                    }
                }
            }
            try Task.checkCancellation()

            // ── 5. Links → groups ──────────────────────────────────────────────────────
            let links = LinkBuilder.build(records: records, pairs: pairs, residuals: residuals,
                                          thresholds: thresholds)
            let groups = DuplicateGrouper.build(records: records, links: links,
                                                requireBothFolders: configuration.requiresBothFolders)
            try Task.checkCancellation()
            await cache.save()

            return ScanResult(groups: groups,
                              imagesScanned: records.count,
                              bytesScanned: records.reduce(0) { $0 + $1.fileSize },
                              issues: issues,
                              duration: Date().timeIntervalSince(started),
                              cacheHits: state.cacheHits)
        } catch {
            // Keep whatever was fingerprinted so far, then propagate (cancellation included).
            await cache.save()
            throw error
        }
    }

    // MARK: - Per-file work

    private func process(_ entry: FileEntry, needsSHA: Bool) async -> Outcome {
        if Task.isCancelled { return .cancelled }
        do {
            var info: CachedInfo
            var changed = false
            var hit = false

            if let cached = await cache.lookup(path: entry.id, size: entry.size, modified: entry.modified) {
                info = cached
                hit = true
            } else {
                let analysis = try ImageAnalyzer.analyze(url: entry.url)
                info = CachedInfo(width: analysis.width, height: analysis.height,
                                  format: analysis.format, metadataScore: analysis.metadataScore,
                                  fingerprint: analysis.fingerprint, sha256: nil,
                                  captureTime: analysis.captureTime, cameraModel: analysis.cameraModel)
                changed = true
            }

            if needsSHA && info.sha256 == nil {
                info.sha256 = try SHA256Hasher.hash(fileAt: entry.url, isCancelled: { Task.isCancelled })
                changed = true
            }
            if changed {
                await cache.store(path: entry.id, size: entry.size, modified: entry.modified, info: info)
            }

            let record = ImageRecord(
                id: entry.id, url: entry.url, role: entry.role,
                fileSize: entry.size, modified: entry.modified,
                pixelWidth: info.width, pixelHeight: info.height,
                format: info.format, metadataScore: info.metadataScore,
                sha256: info.sha256, fingerprint: info.fingerprint,
                captureTime: info.captureTime, cameraModel: info.cameraModel
            )
            return .record(record, cacheHit: hit && !changed)
        } catch is CancellationError {
            return .cancelled
        } catch {
            // Corrupt file, file removed mid-scan, permission denied, …: report and move on.
            let message = Self.describe(error, path: entry.url.path)
            return .failed(ScanIssue(path: entry.url.path, message: message))
        }
    }

    // MARK: - Helpers

    private static func describe(_ error: Error, path: String) -> String {
        if let scanError = error as? ScanError { return scanError.localizedDescription }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain {
            switch ns.code {
            case NSFileReadNoSuchFileError, NSFileNoSuchFileError:
                return "File disappeared during the scan"
            case NSFileReadNoPermissionError:
                return "No permission to read this file"
            default: break
            }
        }
        return error.localizedDescription
    }

    private static func validate(roots: [URL]) throws {
        let fm = FileManager.default
        for url in roots {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw ScanError.invalidFolder("“\(url.lastPathComponent)” is not an accessible folder.")
            }
            guard fm.isReadableFile(atPath: url.path) else {
                throw ScanError.invalidFolder("No permission to read “\(url.lastPathComponent)”. Choose the folder again to grant access.")
            }
        }
        if roots.count == 2 {
            let a = roots[0].resolvingSymlinksInPath().path
            let b = roots[1].resolvingSymlinksInPath().path
            if a == b {
                throw ScanError.invalidFolder("Folder A and Folder B are the same folder. Choose two different folders.")
            }
        }
    }

    private static func overlaps(_ a: URL, _ b: URL) -> Bool {
        let pa = a.resolvingSymlinksInPath().path + "/"
        let pb = b.resolvingSymlinksInPath().path + "/"
        return pa.hasPrefix(pb) || pb.hasPrefix(pa)
    }
}
