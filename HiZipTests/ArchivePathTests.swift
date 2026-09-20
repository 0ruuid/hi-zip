import XCTest
@testable import HiZip

final class ArchivePathTests: XCTestCase {
    func testNormalizeRemovesRedundantComponentsAndRejectsTraversal() {
        XCTAssertEqual(ArchivePath.normalize("/folder/./note.txt/"), "folder/note.txt")
        XCTAssertNil(ArchivePath.normalize("../outside.txt"))
        XCTAssertNil(ArchivePath.normalize("folder/../../outside.txt"))
    }

    func testNormalizedSelectionRemovesDescendantsAndJunk() {
        let result = ArchivePath.normalizedSelection([
            "folder/file.txt",
            "folder",
            "__MACOSX/metadata",
            ".DS_Store",
            "README.md"
        ])

        XCTAssertEqual(Set(result ?? []), Set(["folder", "README.md"]))
    }

    func testRelativeOutputPathFlattensSelectedNestedPath() {
        XCTAssertEqual(
            ArchivePath.relativeOutputPath(
                for: "Projects/HiZip/README.md",
                selectedPaths: ["Projects/HiZip"],
                flattenSelectedPaths: true
            ),
            "HiZip/README.md"
        )
        XCTAssertEqual(ArchivePath.topLevelComponent(of: "HiZip/README.md"), "HiZip")
    }
}
