import SwiftUI
import AppKit
import DedupeCore

// MARK: - Small supporting types

enum SidebarItem: Hashable {
    case dashboard, singleFolder, twoFolders, results, history, versionHistory
}

enum ScanKind: String, Codable {
    case single, two
}

/// Explicit user decision for one image. "Undecided" is the absence of an entry.
enum Decision {
    case keep, delete
}

enum FolderSlot: Hashable {
    case single, a, b
}

enum ResultFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case exact = "Exact"
    case identical = "Identical"
    case edited = "Edited"
    case similar = "Similar"
    var id: String { rawValue }

    func matches(_ kind: MatchKind) -> Bool {
        switch self {
        case .all: return true
        case .exact: return kind == .exactDuplicate
        case .identical: return kind == .visuallyIdentical
        case .edited: return kind == .editedVersion
        case .similar: return kind == .similar
        }
    }
}

enum ScanState {
    case idle
    case scanning(ScanProgress)
    case failed(String)
}

enum DeletionPhase {
    case review
    case working
    case done(DeletionReport)
}

struct PreviewRequest: Identifiable {
    let id = UUID()
    let groupID: UUID
    let leftID: String
    let rightID: String?
}

struct PendingLastCopy {
    let groupID: UUID
    let imageID: String
}

struct ScanSummary {
    let kind: ScanKind
    let date: Date
    let imagesScanned: Int
    let bytesScanned: Int64
    let duration: TimeInterval
    let cacheHits: Int
    let unreadable: Int
}

struct ScanHistoryEntry: Codable, Identifiable {
    var id = UUID()
    let date: Date
    let kind: ScanKind
    let folderPaths: [String]
    let imagesScanned: Int
    let groupCount: Int
    let recoverableBytes: Int64
    let duration: Double
}

// MARK: - Model

@MainActor
final class AppModel: ObservableObject {

    // Navigation
    @Published var selection: SidebarItem? = .dashboard

    // Scan setup
    @Published private(set) var folders: [FolderSlot: URL] = [:]
    @Published var recursive = true
    @Published var minimumSimilarity = 85.0
    @Published var includeSimilar = true

    // Scan state & results
    @Published private(set) var scanState: ScanState = .idle
    @Published private(set) var groups: [DuplicateGroup] = []
    @Published private(set) var decisions: [String: Decision] = [:]
    /// Groups where the user explicitly chose to delete every copy.
    @Published private(set) var explicitAllDelete: Set<UUID> = []
    @Published private(set) var issues: [ScanIssue] = []
    @Published private(set) var resultsKind: ScanKind?
    @Published private(set) var lastScan: ScanSummary?
    @Published var filter: ResultFilter = .all

    // Appearance and zoom (remembered between launches)
    @Published var appearance: AppearanceMode {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey) }
    }
    /// Photos per row in the results (1 = largest cards, 6 = smallest). More than this wrap to a new row.
    @Published var cardColumns: Int {
        didSet { UserDefaults.standard.set(cardColumns, forKey: Self.columnsKey) }
    }
    /// Zoom factor of the photo in the preview / compare window (1 = fit to window).
    @Published var previewZoom: CGFloat = 1

    // Sheets / alerts
    @Published var previewRequest: PreviewRequest?
    @Published var pendingLastCopy: PendingLastCopy?
    @Published var reviewPlan: DeletionPlan?
    @Published var deletionPhase: DeletionPhase = .review
    @Published var banner: String?

    // History & cache
    @Published private(set) var history: [ScanHistoryEntry] = []
    @Published private(set) var cacheBytes: Int64 = 0

    private let cache: FingerprintCache
    private let engine: ScanEngine
    private let bookmarks = BookmarkStore()
    private var scanTask: Task<Void, Never>?
    private var bannerTask: Task<Void, Never>?
    /// URLs we called `startAccessingSecurityScopedResource()` on. Kept open for the app's lifetime
    /// so scanning, previewing and moving files to the Trash keep working in a sandbox.
    private var scopedURLs: [URL] = []

    private var requireBothFolders = false

    private static let historyKey = "scanHistory.v1"
    private static let appearanceKey = "appearance.v1"
    private static let columnsKey = "cardColumns.v1"
    static let columnRange: ClosedRange<Int> = 1...6
    static let defaultColumns = 3

    init() {
        let defaults = UserDefaults.standard
        self.appearance = defaults.string(forKey: Self.appearanceKey)
            .flatMap { AppearanceMode(rawValue: $0) } ?? .system
        let savedColumns = defaults.integer(forKey: Self.columnsKey)
        self.cardColumns = Self.columnRange.contains(savedColumns) ? savedColumns : Self.defaultColumns

        let cache = FingerprintCache()
        self.cache = cache
        self.engine = ScanEngine(cache: cache)
        loadHistory()
        refreshCacheSize()
    }

    // MARK: - Derived values

    var isScanning: Bool {
        if case .scanning = scanState { return true }
        return false
    }

    var deletionIDs: Set<String> {
        Set(decisions.compactMap { $0.value == .delete ? $0.key : nil })
    }

    var storage: StorageSummary {
        StorageCalculator.summarize(groups: groups, deletions: deletionIDs)
    }

    func group(withID id: UUID) -> DuplicateGroup? {
        groups.first { $0.id == id }
    }

    /// Groups matching the current filter, with their stable position in the full list.
    var visibleGroups: [(number: Int, group: DuplicateGroup)] {
        var result: [(number: Int, group: DuplicateGroup)] = []
        for (index, group) in groups.enumerated() where filter.matches(group.kind) {
            result.append((number: index + 1, group: group))
        }
        return result
    }

    func count(for filter: ResultFilter) -> Int {
        groups.filter { filter.matches($0.kind) }.count
    }

    // MARK: - Folder selection

    func chooseFolder(_ slot: FolderSlot) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Choose"
        switch slot {
        case .single: panel.message = "Choose a folder of photos to scan"
        case .a: panel.message = "Choose Folder A"
        case .b: panel.message = "Choose Folder B"
        }
        if panel.runModal() == .OK, let url = panel.url {
            setFolder(url, for: slot)
        }
    }

    func setFolder(_ url: URL, for slot: FolderSlot) {
        if url.startAccessingSecurityScopedResource() { scopedURLs.append(url) }
        bookmarks.save(url)
        folders[slot] = url
    }

    func clearFolder(_ slot: FolderSlot) {
        folders[slot] = nil
    }

    // MARK: - Scanning

    func startScan(_ kind: ScanKind) {
        guard !isScanning else { return }

        let mode: ScanConfiguration.Mode
        switch kind {
        case .single:
            guard let url = folders[.single] else { return }
            mode = .singleFolder(url)
        case .two:
            guard let a = folders[.a], let b = folders[.b] else { return }
            mode = .twoFolders(a, b)
        }

        let configuration = ScanConfiguration(mode: mode,
                                              recursive: recursive,
                                              minimumSimilarityPercent: minimumSimilarity,
                                              includeSimilar: includeSimilar)
        requireBothFolders = configuration.requiresBothFolders
        scanState = .scanning(ScanProgress(phase: .discovering))
        banner = nil

        let engine = self.engine
        let handler: @Sendable (ScanProgress) -> Void = { [weak self] progress in
            Task { @MainActor in self?.receive(progress) }
        }

        scanTask = Task { [weak self] in
            do {
                let result = try await engine.run(configuration: configuration, progress: handler)
                self?.finishScan(result, kind: kind, configuration: configuration)
            } catch is CancellationError {
                self?.scanState = .idle
                self?.showBanner("Scan cancelled. Progress so far is cached, so scanning again will be faster.")
            } catch {
                self?.scanState = .failed(error.localizedDescription)
            }
            self?.scanTask = nil
        }
    }

    func cancelScan() {
        scanTask?.cancel()
    }

    private func receive(_ progress: ScanProgress) {
        // Progress updates hop threads; ignore a late one that would move the bar backwards.
        if case .scanning(let current) = scanState,
           current.phase == progress.phase, current.processed > progress.processed {
            return
        }
        if isScanning { scanState = .scanning(progress) }
    }

    private func finishScan(_ result: ScanResult, kind: ScanKind, configuration: ScanConfiguration) {
        groups = result.groups
        decisions = [:]
        explicitAllDelete = []
        issues = result.issues
        resultsKind = kind
        filter = .all
        lastScan = ScanSummary(kind: kind, date: Date(), imagesScanned: result.imagesScanned,
                               bytesScanned: result.bytesScanned, duration: result.duration,
                               cacheHits: result.cacheHits,
                               unreadable: result.issues.count)

        let paths: [String]
        switch configuration.mode {
        case .singleFolder(let url): paths = [url.path]
        case .twoFolders(let a, let b): paths = [a.path, b.path]
        }
        let entry = ScanHistoryEntry(date: Date(), kind: kind, folderPaths: paths,
                                     imagesScanned: result.imagesScanned,
                                     groupCount: result.groups.count,
                                     recoverableBytes: storage.recoverableBytes,
                                     duration: result.duration)
        history.insert(entry, at: 0)
        if history.count > 50 { history.removeLast(history.count - 50) }
        saveHistory()

        scanState = .idle
        selection = .results
        refreshCacheSize()
    }

    // MARK: - Keep / Delete decisions

    func decision(for id: String) -> Decision? { decisions[id] }

    /// Clicking an already active button clears the decision.
    func toggle(_ decision: Decision, for member: GroupMember, in group: DuplicateGroup) {
        if decisions[member.id] == decision {
            setDecision(nil, for: member.id, in: group)
        } else {
            setDecision(decision, for: member.id, in: group)
        }
    }

    /// Safety rule: marking the last remaining copy of a group for deletion is refused and
    /// replaced by an explicit confirmation (`pendingLastCopy`).
    func setDecision(_ decision: Decision?, for id: String, in group: DuplicateGroup) {
        if decision == .delete {
            let anotherCopyRemains = group.members.contains { $0.id != id && decisions[$0.id] != .delete }
            if !anotherCopyRemains && !explicitAllDelete.contains(group.id) {
                pendingLastCopy = PendingLastCopy(groupID: group.id, imageID: id)
                return
            }
        }
        decisions[id] = decision          // assigning nil removes the entry
        revokeExplicitIfProtected(group)
    }

    func confirmDeletingLastCopy() {
        guard let pending = pendingLastCopy else { return }
        pendingLastCopy = nil
        decisions[pending.imageID] = .delete
        explicitAllDelete.insert(pending.groupID)
    }

    /// Keep this image, mark every other image of the group for deletion.
    func keepOnly(_ member: GroupMember, in group: DuplicateGroup) {
        for other in group.members {
            decisions[other.id] = (other.id == member.id) ? .keep : .delete
        }
        explicitAllDelete.remove(group.id)
    }

    func applySuggestion(to group: DuplicateGroup) {
        keepOnly(group.reference, in: group)
    }

    /// Applies the suggestion to every exact / visually identical group. Groups with edited
    /// versions or look-alike shots are deliberately skipped: which one to keep (original or edit)
    /// is your call. Nothing is deleted by this.
    func applySuggestionsToCertainGroups() {
        var applied = 0
        for group in groups where group.kind <= .visuallyIdentical {
            keepOnly(group.reference, in: group)
            applied += 1
        }
        showBanner(applied == 0
                   ? "No exact or visually identical groups to apply."
                   : "Suggestions applied to \(Fmt.count(applied, "group")). Nothing has been deleted yet – use Review & Delete.")
    }

    /// Keep every image known to be the ORIGINAL (from the file names, e.g. IMG_1234) and mark
    /// their edited versions (IMG_E1234) for deletion. Images with unknown role are left alone.
    func keepOriginals(in group: DuplicateGroup) {
        applyRole(.original, in: group)
    }

    /// The opposite: keep the edited versions, mark the originals for deletion.
    func keepEdited(in group: DuplicateGroup) {
        applyRole(.edited, in: group)
    }

    private func applyRole(_ keep: VersionRole, in group: DuplicateGroup) {
        for member in group.members {
            guard let role = member.role else { continue }
            decisions[member.id] = (role == keep) ? .keep : .delete
        }
        revokeExplicitIfProtected(group)
    }

    func clearDecisions() {
        decisions = [:]
        explicitAllDelete = []
    }

    func clearDecisions(in group: DuplicateGroup) {
        for member in group.members { decisions[member.id] = nil }
        explicitAllDelete.remove(group.id)
    }

    private func revokeExplicitIfProtected(_ group: DuplicateGroup) {
        guard explicitAllDelete.contains(group.id) else { return }
        if group.members.contains(where: { decisions[$0.id] != .delete }) {
            explicitAllDelete.remove(group.id)
        }
    }

    // MARK: - Zoom

    /// Zoom in = bigger cards = fewer photos per row.
    func setColumns(_ value: Int) {
        cardColumns = min(max(value, Self.columnRange.lowerBound), Self.columnRange.upperBound)
    }

    /// ⌘+ : inside the photo preview it zooms the picture, otherwise it enlarges the result cards.
    func zoomIn() {
        if previewRequest != nil {
            previewZoom = min(8, previewZoom * 1.25)
        } else {
            setColumns(cardColumns - 1)
        }
    }

    /// ⌘− : the opposite of `zoomIn()`.
    func zoomOut() {
        if previewRequest != nil {
            previewZoom = max(1, previewZoom / 1.25)
        } else {
            setColumns(cardColumns + 1)
        }
    }

    /// ⌘0
    func resetZoom() {
        if previewRequest != nil {
            previewZoom = 1
        } else {
            setColumns(Self.defaultColumns)
        }
    }

    // MARK: - Preview

    func showPreview(of memberID: String, in group: DuplicateGroup) {
        previewZoom = 1
        previewRequest = PreviewRequest(groupID: group.id, leftID: memberID, rightID: nil)
    }

    func showComparison(_ leftID: String, _ rightID: String, in group: DuplicateGroup) {
        previewZoom = 1
        previewRequest = PreviewRequest(groupID: group.id, leftID: leftID, rightID: rightID)
    }

    // MARK: - Review & delete

    func prepareReview() {
        let plan = TrashService.makePlan(groups: groups,
                                         deletions: deletionIDs,
                                         explicitlyAllowedEmptyGroups: explicitAllDelete)
        guard !plan.groups.isEmpty else {
            showBanner("Nothing is marked for deletion.")
            return
        }
        deletionPhase = .review
        reviewPlan = plan
    }

    func dismissReview() {
        reviewPlan = nil
        deletionPhase = .review
    }

    func executeDeletion(_ plan: DeletionPlan) {
        guard case .review = deletionPhase else { return }
        deletionPhase = .working
        Task {
            let report = await Task.detached(priority: .userInitiated) {
                TrashService.execute(plan: plan)
            }.value
            applyDeletionReport(report)
            deletionPhase = .done(report)
        }
    }

    /// Removes trashed files from the results and rebuilds the affected groups.
    private func applyDeletionReport(_ report: DeletionReport) {
        let removed = Set(report.trashed.map { $0.id })
        guard !removed.isEmpty else { return }

        var rebuilt: [DuplicateGroup] = []
        for group in groups {
            if group.members.allSatisfy({ !removed.contains($0.id) }) {
                rebuilt.append(group)
            } else {
                // Re-links the survivors; a group whose bridge photo was deleted may split in two.
                rebuilt.append(contentsOf: DuplicateGrouper.rebuild(group: group, removing: removed,
                                                                    requireBothFolders: requireBothFolders))
            }
        }
        groups = rebuilt

        let liveGroupIDs = Set(rebuilt.map { $0.id })
        for id in removed { decisions[id] = nil }
        explicitAllDelete = explicitAllDelete.intersection(liveGroupIDs)

        if let preview = previewRequest, !liveGroupIDs.contains(preview.groupID) {
            previewRequest = nil
        }
    }

    // MARK: - History & cache

    func prepareRescan(_ entry: ScanHistoryEntry) {
        let slots: [FolderSlot] = entry.kind == .single ? [.single] : [.a, .b]
        for (slot, path) in zip(slots, entry.folderPaths) {
            if let url = bookmarks.resolve(path: path) {
                setFolder(url, for: slot)
            } else if FileManager.default.fileExists(atPath: path) {
                setFolder(URL(fileURLWithPath: path, isDirectory: true), for: slot)
            } else {
                showBanner("The folder “\((path as NSString).lastPathComponent)” could not be found.")
            }
        }
        selection = entry.kind == .single ? .singleFolder : .twoFolders
    }

    func clearHistory() {
        history = []
        saveHistory()
    }

    func clearCache() {
        Task {
            await cache.clear()
            cacheBytes = 0
            showBanner("Fingerprint cache cleared. The next scan will re-analyse every image.")
        }
    }

    func refreshCacheSize() {
        Task { cacheBytes = await cache.diskSize() }
    }

    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: Self.historyKey),
              let decoded = try? JSONDecoder().decode([ScanHistoryEntry].self, from: data) else { return }
        history = decoded
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Self.historyKey)
        }
    }

    // MARK: - Banner

    func showBanner(_ text: String) {
        banner = text
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if !Task.isCancelled { self?.banner = nil }
        }
    }
}
