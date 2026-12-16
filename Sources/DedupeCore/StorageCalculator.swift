import Foundation

public struct StorageSummary: Sendable, Equatable {
    /// Combined size of every image that is part of a group (keepers included).
    public var totalBytesInGroups: Int64 = 0
    /// Size of the redundant copies in *exact* and *visually identical* groups – everything but the
    /// suggested keeper of each group. This is what the user can realistically reclaim.
    public var recoverableBytes: Int64 = 0
    /// Same measure for "similar" groups. Shown separately because those are not
    /// duplicates; the user must decide.
    public var similarBytes: Int64 = 0
    /// Size of the images currently marked DELETE.
    public var selectedBytes: Int64 = 0
    public var selectedCount: Int = 0
    public var groupCount: Int = 0
    public var imageCount: Int = 0

    public init() {}
}

public enum StorageCalculator {

    /// - Parameters:
    ///   - groups: current duplicate groups.
    ///   - deletions: ids (paths) of the images marked DELETE.
    public static func summarize(groups: [DuplicateGroup], deletions: Set<String>) -> StorageSummary {
        var summary = StorageSummary()
        summary.groupCount = groups.count
        for group in groups {
            summary.imageCount += group.members.count
            summary.totalBytesInGroups += group.totalBytes
            if group.kind == .similar {
                summary.similarBytes += group.redundantBytes
            } else {
                summary.recoverableBytes += group.redundantBytes
            }
            for member in group.members where deletions.contains(member.id) {
                summary.selectedBytes += member.image.fileSize
                summary.selectedCount += 1
            }
        }
        return summary
    }
}
