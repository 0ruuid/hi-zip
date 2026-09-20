import XCTest
@testable import HiZip

final class ArchiveFormatTests: XCTestCase {
    func testMatchingPrefersCompoundExtensions() {
        XCTAssertEqual(ArchiveFormat.matching(url: URL(fileURLWithPath: "/tmp/archive.tar.gz")), .tarGz)
        XCTAssertEqual(ArchiveFormat.matching(url: URL(fileURLWithPath: "/tmp/archive.tar.xz")), .tarXz)
        XCTAssertEqual(ArchiveFormat.matching(url: URL(fileURLWithPath: "/tmp/archive.7z")), .sevenZip)
    }

    func testMatchingIsCaseInsensitiveAndRejectsUnknownExtensions() {
        XCTAssertEqual(ArchiveFormat.matching(url: URL(fileURLWithPath: "/tmp/ARCHIVE.RAR")), .rar)
        XCTAssertNil(ArchiveFormat.matching(url: URL(fileURLWithPath: "/tmp/archive.zip.bak")))
    }

    func testSupportedTypesCoverAllArchiveFormats() {
        XCTAssertEqual(ArchiveFormat.allTypes.count, ArchiveFormat.allCases.count)
        XCTAssertEqual(AppSettings.ArchiveFormatPreference.matching(url: URL(fileURLWithPath: "/tmp/archive.tar.gz")), .tarGz)
    }
}
