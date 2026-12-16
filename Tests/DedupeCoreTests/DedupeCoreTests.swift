import XCTest
import CoreGraphics
import UniformTypeIdentifiers
@testable import DedupeCore

final class DedupeCoreTests: XCTestCase {

    private var root: URL!
    private var cacheDirectory: URL { root.appendingPathComponent("_cache", isDirectory: true) }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoDedupeTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Helpers

    private func folder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func engine() -> ScanEngine {
        ScanEngine(cache: FingerprintCache(directory: cacheDirectory))
    }

    private func scan(_ mode: ScanConfiguration.Mode,
                      recursive: Bool = true,
                      includeSimilar: Bool = true,
                      similarity: Double = 85) async throws -> ScanResult {
        let configuration = ScanConfiguration(mode: mode, recursive: recursive,
                                              minimumSimilarityPercent: similarity,
                                              includeSimilar: includeSimilar)
        return try await engine().run(configuration: configuration, progress: { _ in })
    }

    // MARK: Low-level pieces

    func testSHA256MatchesKnownVector() throws {
        let url = root.appendingPathComponent("abc.txt")
        try Data("abc".utf8).write(to: url)
        XCTAssertEqual(try SHA256Hasher.hash(fileAt: url),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testBoxResizeOfConstantImageStaysConstant() {
        let source = [Double](repeating: 77, count: 64 * 64)
        let out = PerceptualHash.boxResize(source, width: 64, height: 64, toWidth: 9, toHeight: 8)
        XCTAssertEqual(out.count, 72)
        XCTAssertTrue(out.allSatisfy { abs($0 - 77) < 1e-9 })
    }

    func testBKTreeQueryMatchesBruteForce() {
        var rng = SplitMix64(state: 42)
        var hashes: [UInt64] = []
        for _ in 0..<300 {
            // Mix of random hashes and near-copies of earlier ones, so there are real neighbours.
            if let base = hashes.randomElement(using: &rng), Bool.random(using: &rng) {
                var h = base
                for _ in 0..<Int.random(in: 0...6, using: &rng) { h ^= UInt64(1) << UInt64.random(in: 0..<64, using: &rng) }
                hashes.append(h)
            } else {
                hashes.append(rng.next())
            }
        }
        var tree = BKTree()
        for (i, h) in hashes.enumerated() { tree.insert(hash: h, item: i) }

        for probe in hashes.prefix(40) {
            for radius in [0, 3, 8, 14] {
                let expected = Set(hashes.indices.filter { PerceptualHash.hamming(hashes[$0], probe) <= radius })
                XCTAssertEqual(Set(tree.query(hash: probe, radius: radius)), expected, "radius \(radius)")
            }
        }
    }

    // MARK: Single folder

    func testExactDuplicatesWithDifferentNamesAreGrouped() async throws {
        let dir = try folder("single")
        let image = TestImages.make(seed: 1)
        let original = try TestImages.write(image, to: dir.appendingPathComponent("holiday.png"), type: .png)
        try FileManager.default.copyItem(at: original, to: dir.appendingPathComponent("copy of something else.png"))
        // A third copy in a nested subfolder, again with a different name.
        let nested = try folder("single/sub")
        try FileManager.default.copyItem(at: original, to: nested.appendingPathComponent("IMG_0001.png"))

        let result = try await scan(.singleFolder(dir))
        XCTAssertEqual(result.groups.count, 1)
        let group = try XCTUnwrap(result.groups.first)
        XCTAssertEqual(group.kind, .exactDuplicate)
        XCTAssertEqual(group.members.count, 3)
        XCTAssertTrue(group.members.dropFirst().allSatisfy { $0.kind == .exactDuplicate && $0.similarity == 100 })
    }

    func testSamePictureInDifferentFormatsAndResolutionsIsVisuallyIdentical() async throws {
        let dir = try folder("formats")
        let image = TestImages.make(seed: 7, width: 1200, height: 800)
        try TestImages.write(image, to: dir.appendingPathComponent("a.png"), type: .png)
        try TestImages.write(image, to: dir.appendingPathComponent("b.tiff"), type: .tiff)
        let small = TestImages.resized(image, width: 600, height: 400)
        try TestImages.write(small, to: dir.appendingPathComponent("c_small.jpg"), type: .jpeg, quality: 0.5)

        let result = try await scan(.singleFolder(dir))
        XCTAssertEqual(result.groups.count, 1)
        let group = try XCTUnwrap(result.groups.first)
        XCTAssertEqual(group.members.count, 3)
        XCTAssertEqual(group.kind, .visuallyIdentical)
        XCTAssertEqual(group.reference.image.pixelCount, 1200 * 800, "highest resolution must be suggested")
        XCTAssertTrue(group.members.dropFirst().allSatisfy { $0.similarity < 100 && $0.similarity > 90 })
        XCTAssertEqual(Set(group.members.map { $0.image.format }), ["PNG", "TIFF", "JPEG"])
    }

    func testDifferentPhotographsAreNeverGrouped() async throws {
        let dir = try folder("different")
        for seed in 1...6 {
            try TestImages.write(TestImages.make(seed: UInt64(seed)),
                                 to: dir.appendingPathComponent("photo\(seed).png"), type: .png)
        }
        let result = try await scan(.singleFolder(dir))
        XCTAssertEqual(result.imagesScanned, 6)
        XCTAssertTrue(result.groups.isEmpty)
    }

    func testEditedCopyIsNeverCalledVisuallyIdentical() async throws {
        let dir = try folder("edited")
        try TestImages.write(TestImages.make(seed: 9), to: dir.appendingPathComponent("original.png"), type: .png)
        try TestImages.write(TestImages.make(seed: 9, extraObject: true),
                             to: dir.appendingPathComponent("edited.png"), type: .png)

        // Whatever the app decides about a heavily edited copy, it must never claim the
        // pictures are exact or visually identical.
        for includeSimilar in [true, false] {
            let result = try await scan(.singleFolder(dir), includeSimilar: includeSimilar)
            XCTAssertTrue(result.groups.allSatisfy { $0.kind >= .editedVersion })
        }
    }

    func testNonRecursiveScanIgnoresSubfolders() async throws {
        let dir = try folder("nested")
        let image = TestImages.make(seed: 3)
        try TestImages.write(image, to: dir.appendingPathComponent("top.png"), type: .png)
        try TestImages.write(image, to: dir.appendingPathComponent("deep/er/inner.png"), type: .png)

        let flat = try await scan(.singleFolder(dir), recursive: false)
        XCTAssertEqual(flat.imagesScanned, 1)
        XCTAssertTrue(flat.groups.isEmpty)

        let deep = try await scan(.singleFolder(dir), recursive: true)
        XCTAssertEqual(deep.imagesScanned, 2)
        XCTAssertEqual(deep.groups.count, 1)
    }

    func testCorruptFilesAreReportedAndDoNotStopTheScan() async throws {
        let dir = try folder("corrupt")
        try TestImages.write(TestImages.make(seed: 4), to: dir.appendingPathComponent("good.png"), type: .png)
        try Data((0..<2048).map { _ in UInt8.random(in: 0...255) })
            .write(to: dir.appendingPathComponent("broken.jpg"))

        let result = try await scan(.singleFolder(dir))
        XCTAssertEqual(result.imagesScanned, 1)
        XCTAssertEqual(result.issues.count, 1)
        XCTAssertEqual((result.issues[0].path as NSString).lastPathComponent, "broken.jpg")
    }

    func testMoreThanTwoCopiesFormOneGroup() async throws {
        let dir = try folder("many")
        let image = TestImages.make(seed: 12, width: 1000, height: 700)
        try TestImages.write(image, to: dir.appendingPathComponent("1.png"), type: .png)
        try TestImages.write(image, to: dir.appendingPathComponent("2.tiff"), type: .tiff)
        try TestImages.write(TestImages.resized(image, width: 500, height: 350),
                             to: dir.appendingPathComponent("3.jpg"), type: .jpeg, quality: 0.7)
        try TestImages.write(TestImages.resized(image, width: 250, height: 175),
                             to: dir.appendingPathComponent("4.png"), type: .png)

        let result = try await scan(.singleFolder(dir))
        XCTAssertEqual(result.groups.count, 1)
        XCTAssertEqual(result.groups[0].members.count, 4)
    }

    // MARK: Two folders

    func testTwoFolderModeOnlyReportsPhotosPresentInBothFolders() async throws {
        let a = try folder("A"), b = try folder("B")
        let shared = TestImages.make(seed: 20, width: 1000, height: 750)
        try TestImages.write(shared, to: a.appendingPathComponent("sunrise.png"), type: .png)
        try TestImages.write(TestImages.resized(shared, width: 500, height: 375),
                             to: b.appendingPathComponent("morning.jpg"), type: .jpeg, quality: 0.8)

        // Duplicates that exist only inside A must NOT be listed in two-folder mode.
        let onlyInA = TestImages.make(seed: 21)
        try TestImages.write(onlyInA, to: a.appendingPathComponent("a1.png"), type: .png)
        try TestImages.write(onlyInA, to: a.appendingPathComponent("a2.png"), type: .png)
        // Unique photo in B.
        try TestImages.write(TestImages.make(seed: 22), to: b.appendingPathComponent("b_only.png"), type: .png)

        let result = try await scan(.twoFolders(a, b))
        XCTAssertEqual(result.groups.count, 1)
        let group = try XCTUnwrap(result.groups.first)
        XCTAssertEqual(Set(group.members.map { $0.image.role }), [.folderA, .folderB])
        XCTAssertEqual(group.reference.image.role, .folderA, "A's file is higher resolution")
    }

    func testTwoFolderModeRejectsIdenticalFolders() async throws {
        let a = try folder("same")
        do {
            _ = try await scan(.twoFolders(a, a))
            XCTFail("Expected an error for identical folders")
        } catch is ScanError {
            // expected
        }
    }

    // MARK: Cache & cancellation

    func testSecondScanUsesTheFingerprintCache() async throws {
        let dir = try folder("cached")
        for seed in 1...4 {
            try TestImages.write(TestImages.make(seed: UInt64(seed)),
                                 to: dir.appendingPathComponent("\(seed).png"), type: .png)
        }
        let first = try await scan(.singleFolder(dir))
        XCTAssertEqual(first.cacheHits, 0)

        // A brand-new engine and cache instance must pick the fingerprints up from disk.
        let second = try await scan(.singleFolder(dir))
        XCTAssertEqual(second.imagesScanned, 4)
        XCTAssertEqual(second.cacheHits, 4)
    }

    func testChangedFileInvalidatesItsCacheEntry() async throws {
        let dir = try folder("changed")
        let url = dir.appendingPathComponent("p.png")
        try TestImages.write(TestImages.make(seed: 5), to: url, type: .png)
        _ = try await scan(.singleFolder(dir))

        // Replace the file with a different picture (new size and modification time).
        try FileManager.default.removeItem(at: url)
        try TestImages.write(TestImages.make(seed: 6, width: 640, height: 480), to: url, type: .png)
        let second = try await scan(.singleFolder(dir))
        XCTAssertEqual(second.cacheHits, 0)
    }

    func testCancellingStopsTheScan() async throws {
        let dir = try folder("cancel")
        for seed in 1...12 {
            try TestImages.write(TestImages.make(seed: UInt64(seed)),
                                 to: dir.appendingPathComponent("\(seed).png"), type: .png)
        }
        let engine = self.engine()
        let task = Task {
            try await engine.run(configuration: ScanConfiguration(mode: .singleFolder(dir)),
                                 progress: { _ in })
        }
        task.cancel()
        do {
            _ = try await task.value      // finishing before the cancel took effect is acceptable
        } catch is CancellationError {
            // expected
        }
    }

    // MARK: Safety rules, trash and storage

    private func exactPair() async throws -> (group: DuplicateGroup, files: [URL]) {
        let dir = try folder("pair-\(UUID().uuidString.prefix(6))")
        let first = try TestImages.write(TestImages.make(seed: 30), to: dir.appendingPathComponent("one.png"), type: .png)
        let second = dir.appendingPathComponent("two.png")
        try FileManager.default.copyItem(at: first, to: second)
        let result = try await scan(.singleFolder(dir))
        return (try XCTUnwrap(result.groups.first), [first, second])
    }

    func testPlanNeverDeletesEveryCopyUnlessExplicitlyAllowed() async throws {
        let (group, _) = try await exactPair()
        let allIDs = Set(group.members.map { $0.id })

        let blocked = TrashService.makePlan(groups: [group], deletions: allIDs, explicitlyAllowedEmptyGroups: [])
        XCTAssertEqual(blocked.blockedGroups.count, 1)
        XCTAssertTrue(blocked.filesToTrash.isEmpty, "a group that would lose every copy must be skipped")

        let allowed = TrashService.makePlan(groups: [group], deletions: allIDs, explicitlyAllowedEmptyGroups: [group.id])
        XCTAssertEqual(allowed.filesToTrash.count, 2)

        let normal = TrashService.makePlan(groups: [group], deletions: [group.members[1].id], explicitlyAllowedEmptyGroups: [])
        XCTAssertEqual(normal.filesToTrash.count, 1)
        XCTAssertEqual(normal.groups[0].keep.count, 1)
    }

    func testTrashingMovesOnlyTheChosenFile() async throws {
        let (group, _) = try await exactPair()
        let doomed = group.members[1].image
        let keeper = group.members[0].image

        let plan = TrashService.makePlan(groups: [group], deletions: [doomed.id], explicitlyAllowedEmptyGroups: [])
        let report = TrashService.execute(plan: plan)
        try XCTSkipIf(!report.failed.isEmpty, "Trash is not available in this environment: \(report.failed)")

        XCTAssertEqual(report.trashed.map { $0.id }, [doomed.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: doomed.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: keeper.url.path), "the kept copy must be untouched")
    }

    func testFileModifiedAfterScanIsNotTrashed() async throws {
        let (group, _) = try await exactPair()
        let doomed = group.members[1].image
        let plan = TrashService.makePlan(groups: [group], deletions: [doomed.id], explicitlyAllowedEmptyGroups: [])

        try Data("changed after the scan".utf8).write(to: doomed.url)
        let report = TrashService.execute(plan: plan)

        XCTAssertTrue(report.trashed.isEmpty)
        XCTAssertEqual(report.skipped.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: doomed.url.path))
    }

    func testStorageSummaryTracksSelection() async throws {
        let (group, _) = try await exactPair()
        let copy = group.members[1].image

        let none = StorageCalculator.summarize(groups: [group], deletions: [])
        XCTAssertEqual(none.groupCount, 1)
        XCTAssertEqual(none.totalBytesInGroups, group.members[0].image.fileSize + copy.fileSize)
        XCTAssertEqual(none.recoverableBytes, copy.fileSize)
        XCTAssertEqual(none.selectedBytes, 0)

        let some = StorageCalculator.summarize(groups: [group], deletions: [copy.id])
        XCTAssertEqual(some.selectedBytes, copy.fileSize)
        XCTAssertEqual(some.selectedCount, 1)
    }

    func testRebuildingAGroupAfterRemovalPicksANewReference() async throws {
        let dir = try folder("rebuild")
        let image = TestImages.make(seed: 40, width: 1000, height: 700)
        try TestImages.write(image, to: dir.appendingPathComponent("big.png"), type: .png)
        try TestImages.write(TestImages.resized(image, width: 500, height: 350), to: dir.appendingPathComponent("mid.png"), type: .png)
        try TestImages.write(TestImages.resized(image, width: 250, height: 175), to: dir.appendingPathComponent("small.png"), type: .png)

        let result = try await scan(.singleFolder(dir))
        let group = try XCTUnwrap(result.groups.first)
        XCTAssertEqual(group.members.count, 3)

        let bigID = try XCTUnwrap(group.members.first { $0.image.pixelWidth == 1000 }).id   // "big" was trashed
        let rebuilt = DuplicateGrouper.rebuild(group: group, removing: [bigID], requireBothFolders: false)
        XCTAssertTrue(rebuilt.allSatisfy { g in
            g.members.count >= 2 && !g.members.contains { $0.id == bigID }
        })
        if let survivor = rebuilt.first {
            XCTAssertEqual(survivor.id, group.id, "the largest surviving group keeps the old id")
            XCTAssertEqual(survivor.reference.image.pixelWidth, 500)
        }
    }
}
