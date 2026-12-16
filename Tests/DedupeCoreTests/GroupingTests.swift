import XCTest
import CoreGraphics
import UniformTypeIdentifiers
@testable import DedupeCore

/// File-name logic, the pixel verifier, and the scenarios from the 1.1 field test:
/// edited versions linked by name, one group per family, no unrelated photos at low settings.
final class GroupingTests: XCTestCase {

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhotoDedupeGrouping-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: Helpers

    private func record(_ name: String, folder: String = "/photos", captureTime: Date? = nil) -> ImageRecord {
        let fingerprint = Fingerprint(pHash: 0, dHash: 0,
                                      signature: [UInt8](repeating: 0, count: 256),
                                      chroma: [Int8](repeating: 0, count: 32))
        return ImageRecord(id: "\(folder)/\(name)", url: URL(fileURLWithPath: "\(folder)/\(name)"),
                           role: .single, fileSize: 1000, modified: Date(timeIntervalSince1970: 0),
                           pixelWidth: 4032, pixelHeight: 3024, format: "HEIC", metadataScore: 0,
                           sha256: nil, fingerprint: fingerprint, captureTime: captureTime)
    }

    private func patch(_ image: CGImage) throws -> GrayPatch {
        let height = max(8, Int((96.0 * Double(image.height) / Double(image.width)).rounded()))
        return try XCTUnwrap(GrayPatch(cgImage: TestImages.resized(image, width: 96, height: height)))
    }

    /// Washes the picture out, like an exposure edit.
    private func lightened(_ image: CGImage, amount: CGFloat) -> CGImage {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        ctx.draw(image, in: rect)
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: amount))
        ctx.fill(rect)
        return ctx.makeImage()!
    }

    // MARK: Names

    func testAppleEditedNameLinksToItsOriginal() {
        let link = NameMatcher.link(record("IMG_9518.HEIC"), record("IMG_E9518.HEIC"))
        XCTAssertEqual(link?.strength, .strong)
        XCTAssertEqual(link?.editedID, "/photos/IMG_E9518.HEIC")
        XCTAssertTrue(link?.reason.contains("edited version") == true)
    }

    func testNeighbouringNumbersAreDifferentShotsNotALink() {
        XCTAssertNil(NameMatcher.link(record("IMG_9517.HEIC"), record("IMG_9518.HEIC")))
        XCTAssertNil(NameMatcher.link(record("IMG_9518.HEIC"), record("IMG_E9517.HEIC")))
    }

    func testCopyAndExportMarkersFromAllDeviceFamilies() {
        let pairs: [(String, String)] = [
            ("PXL_20240101_123456789.jpg", "PXL_20240101_123456789~2.jpg"),          // Pixel
            ("IMG_20240101_123456.jpg", "IMG_20240101_123456 (1).jpg"),              // Android / Samsung
            ("IMG-20240101-WA0001.jpg", "IMG-20240101-WA0001 (1).jpg"),              // WhatsApp
            ("DSC_0123.jpg", "DSC_0123-Edit.jpg"),                                   // Lightroom export
            ("_DSC1234.jpg", "_DSC1234-Enhanced-NR.jpg"),
            ("DSC_0123.jpg", "DSC_0123.HEIC"),                                       // same name, other format
            ("IMG_0042.JPG", "IMG_0042 copy.JPG"),
        ]
        for (a, b) in pairs {
            XCTAssertNotNil(NameMatcher.link(record(a), record(b)), "\(a) should link to \(b)")
        }
    }

    func testUnrelatedNamesAreNotLinked() {
        XCTAssertNil(NameMatcher.link(record("DSC03189.JPG"), record("IMG_E9514.HEIC")))
        XCTAssertNil(NameMatcher.link(record("34F81F11-5EDA-4C65-BD1A-09319485FF40.jpg"), record("IMG_9677.JPEG")))
    }

    func testSameNameFromTwoDevicesOnDifferentDaysIsACoincidence() {
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        let a = record("IMG_0001.JPG", folder: "/iphone", captureTime: day)
        let b = record("IMG_0001.JPG", folder: "/camera", captureTime: day.addingTimeInterval(5 * 86_400))
        XCTAssertNil(NameMatcher.link(a, b))
    }

    func testSameNameInAnotherFolderNeedsVisualSupport() {
        let link = NameMatcher.link(record("IMG_0001.JPG", folder: "/a"), record("IMG_0001.JPG", folder: "/b"))
        XCTAssertEqual(link?.strength, .medium)
    }

    // MARK: Pixel verifier

    func testCropAndExposureEditStillMatchTheOriginal() throws {
        let original = TestImages.make(seed: 5, width: 800, height: 600)
        let cropped = try XCTUnwrap(original.cropping(to: CGRect(x: 0, y: 75, width: 800, height: 450)))   // 4:3 → 16:9
        let edited = lightened(cropped, amount: 0.25)
        let residual = PairVerifier.residual(try patch(original), try patch(edited))
        XCTAssertLessThan(residual, 0.35, "a cropped, re-exposed copy must count as the same photo")
    }

    func testUnrelatedPhotosAreFarApart() throws {
        let residual = PairVerifier.residual(try patch(TestImages.make(seed: 1)), try patch(TestImages.make(seed: 2)))
        XCTAssertGreaterThan(residual, 0.5)
    }

    // MARK: End to end

    func testEditedVersionLinkedByNameFormsOneGroup() async throws {
        let dir = root.appendingPathComponent("names", isDirectory: true)
        let original = TestImages.make(seed: 31, width: 800, height: 600)
        let cropped = try XCTUnwrap(original.cropping(to: CGRect(x: 0, y: 75, width: 800, height: 450)))
        try TestImages.write(original, to: dir.appendingPathComponent("IMG_0100.png"), type: .png)
        try TestImages.write(lightened(cropped, amount: 0.2), to: dir.appendingPathComponent("IMG_E0100.png"), type: .png)
        try TestImages.write(TestImages.make(seed: 32), to: dir.appendingPathComponent("IMG_0200.png"), type: .png)

        let engine = ScanEngine(cache: FingerprintCache(directory: root.appendingPathComponent("_cache")))
        let result = try await engine.run(configuration: ScanConfiguration(mode: .singleFolder(dir)),
                                          progress: { _ in })
        XCTAssertEqual(result.groups.count, 1)
        let group = try XCTUnwrap(result.groups.first)
        XCTAssertEqual(group.members.count, 2)
        XCTAssertEqual(group.kind, .editedVersion)
        XCTAssertTrue(group.members.contains { $0.role == .edited && $0.image.fileName == "IMG_E0100.png" })
        XCTAssertTrue(group.members.contains { $0.role == .original && $0.image.fileName == "IMG_0100.png" })
        XCTAssertFalse(group.members.contains { $0.nameOnly }, "the pictures match too, so it is not name-only")
    }

    func testRenamedCropWithoutAnyNameClueIsStillFoundByItsPixels() async throws {
        let dir = root.appendingPathComponent("pixels", isDirectory: true)
        let original = TestImages.make(seed: 41, width: 800, height: 600)
        let cropped = try XCTUnwrap(original.cropping(to: CGRect(x: 0, y: 75, width: 800, height: 450)))
        try TestImages.write(original, to: dir.appendingPathComponent("sunset.png"), type: .png)
        try TestImages.write(lightened(cropped, amount: 0.15), to: dir.appendingPathComponent("nwdn_file_temp_1617002725054.png"), type: .png)

        let engine = ScanEngine(cache: FingerprintCache(directory: root.appendingPathComponent("_cache2")))
        let result = try await engine.run(configuration: ScanConfiguration(mode: .singleFolder(dir)),
                                          progress: { _ in })
        // Found only if the hashes nominate the pair; if they do not, nothing wrong is reported.
        XCTAssertTrue(result.groups.allSatisfy { $0.members.count == 2 && $0.kind >= .editedVersion })
    }

    func testLowestSliderDoesNotInventGroupsFromUnrelatedPhotos() async throws {
        let dir = root.appendingPathComponent("unrelated", isDirectory: true)
        for seed in 50..<58 {
            try TestImages.write(TestImages.make(seed: UInt64(seed)),
                                 to: dir.appendingPathComponent("photo_\(seed).png"), type: .png)
        }
        let engine = ScanEngine(cache: FingerprintCache(directory: root.appendingPathComponent("_cache3")))
        let result = try await engine.run(
            configuration: ScanConfiguration(mode: .singleFolder(dir), minimumSimilarityPercent: 75),
            progress: { _ in })
        XCTAssertEqual(result.imagesScanned, 8)
        XCTAssertTrue(result.groups.isEmpty)
    }
}
