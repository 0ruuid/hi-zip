import XCTest
@testable import HiZip

final class ArchiveEngineTests: XCTestCase {
    func testCreateListAndExtractArchive() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("HiZipTests-\(UUID().uuidString)", isDirectory: true)
        let sourceDirectory = root.appendingPathComponent("folder", isDirectory: true)
        let sourceFile = sourceDirectory.appendingPathComponent("note.txt")
        let archiveURL = root.appendingPathComponent("sample.zip")
        let extractionDirectory = root.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        try Data("hello from HiZip".utf8).write(to: sourceFile)
        defer { try? FileManager.default.removeItem(at: root) }

        let engine = ArchiveEngine()
        let written = try await engine.createArchive(
            from: [ArchiveSource(name: "folder", url: sourceDirectory)],
            to: archiveURL
        )
        XCTAssertEqual(written, 2)

        let entries = try await engine.listContents(of: archiveURL)
        XCTAssertEqual(Set(entries.map(\.path)), Set(["folder", "folder/note.txt"]))

        let extracted = try await engine.extract(
            archiveURL,
            matching: ["folder/note.txt"],
            to: extractionDirectory,
            flattenSelectedPaths: true
        )
        XCTAssertEqual(extracted, 1)
        XCTAssertEqual(try String(contentsOf: extractionDirectory.appendingPathComponent("note.txt")), "hello from HiZip")
    }
}
