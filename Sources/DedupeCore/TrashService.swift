import Foundation

// MARK: - Plan

/// The deletion decisions for one duplicate group, prepared for review.
public struct PlanGroup: Identifiable, Sendable {
    public let id: UUID
    /// Position of the group in the results list (1-based) – shown in the review screen.
    public let number: Int
    public let kind: MatchKind
    public let delete: [ImageRecord]
    /// Everything in the group that is NOT being deleted.
    public let keep: [ImageRecord]
    /// Non-nil when the group is blocked and will be skipped.
    public let blockedReason: String?
}

public struct DeletionPlan: Identifiable, Sendable {
    public let id = UUID()
    public let groups: [PlanGroup]

    /// Groups that will actually be processed.
    public var executableGroups: [PlanGroup] { groups.filter { $0.blockedReason == nil } }
    public var filesToTrash: [ImageRecord] { executableGroups.flatMap { $0.delete } }
    public var totalBytes: Int64 { filesToTrash.reduce(0) { $0 + $1.fileSize } }
    public var blockedGroups: [PlanGroup] { groups.filter { $0.blockedReason != nil } }
    public var isEmpty: Bool { filesToTrash.isEmpty }
}

public struct DeletionReport: Sendable {
    public var trashed: [ImageRecord] = []
    public var skipped: [(image: ImageRecord, reason: String)] = []
    public var failed: [(image: ImageRecord, reason: String)] = []

    public var bytesFreed: Int64 { trashed.reduce(0) { $0 + $1.fileSize } }
}

// MARK: - Service

public enum TrashService {

    /// Builds the plan from the user's decisions and applies the safety rule:
    /// **a group may never lose all of its images**, unless the user explicitly allowed that
    /// for the group (`explicitlyAllowedEmptyGroups`).
    public static func makePlan(groups: [DuplicateGroup],
                                deletions: Set<String>,
                                explicitlyAllowedEmptyGroups: Set<UUID>) -> DeletionPlan {
        var planGroups: [PlanGroup] = []
        for (index, group) in groups.enumerated() {
            let doomed = group.members.filter { deletions.contains($0.id) }.map { $0.image }
            guard !doomed.isEmpty else { continue }
            let kept = group.members.filter { !deletions.contains($0.id) }.map { $0.image }

            var blocked: String?
            if kept.isEmpty && !explicitlyAllowedEmptyGroups.contains(group.id) {
                blocked = "This would delete every copy of the photo. Keep at least one image."
            }
            planGroups.append(PlanGroup(id: group.id, number: index + 1, kind: group.kind,
                                        delete: doomed, keep: kept, blockedReason: blocked))
        }
        return DeletionPlan(groups: planGroups)
    }

    /// Moves the planned files to the Trash. Synchronous; call it from a background task.
    ///
    /// Defensive checks right before each file is touched:
    ///  - a kept copy must still exist on disk (unless deleting all copies was explicitly allowed),
    ///  - the file must still exist,
    ///  - the file must be unchanged since the scan (same size and modification date),
    ///    so a file the user edited in the meantime is never trashed by mistake.
    /// Files go to the Trash via `FileManager.trashItem`, so everything is recoverable from Finder.
    public static func execute(plan: DeletionPlan) -> DeletionReport {
        var report = DeletionReport()
        let fm = FileManager.default

        for group in plan.executableGroups {
            if !group.keep.isEmpty {
                let anyKeeperExists = group.keep.contains { fm.fileExists(atPath: $0.url.path) }
                if !anyKeeperExists {
                    for image in group.delete {
                        report.skipped.append((image, "The copy you chose to keep no longer exists on disk"))
                    }
                    continue
                }
            }

            for image in group.delete {
                guard fm.fileExists(atPath: image.url.path) else {
                    report.skipped.append((image, "File no longer exists"))
                    continue
                }
                let values = try? image.url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                if let modified = values?.contentModificationDate,
                   abs(modified.timeIntervalSince(image.modified)) > 1 {
                    report.skipped.append((image, "File was modified after the scan"))
                    continue
                }
                if let size = values?.fileSize, Int64(size) != image.fileSize {
                    report.skipped.append((image, "File size changed after the scan"))
                    continue
                }
                do {
                    try fm.trashItem(at: image.url, resultingItemURL: nil)
                    report.trashed.append(image)
                } catch {
                    report.failed.append((image, error.localizedDescription))
                }
            }
        }
        return report
    }
}
