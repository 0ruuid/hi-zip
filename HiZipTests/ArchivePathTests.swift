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

    func testInlineRenameSelectsOnlyTheFilenameStem() {
        for (name, folder, expected) in [
            ("Autumn.txt", false, "Autumn"), ("Design.v2", true, "Design.v2"),
            (".gitignore", false, ".gitignore"), ("README", false, "README"),
            ("📷 旅行.照片.jpg", false, "📷 旅行.照片")
        ] {
            let range = WorkspaceNameCell.selectionRange(for: name, isFolder: folder)
            XCTAssertEqual((name as NSString).substring(with: range), expected)
        }
    }
}
