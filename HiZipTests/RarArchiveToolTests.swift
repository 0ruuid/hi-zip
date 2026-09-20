import XCTest
@testable import HiZip

final class RarArchiveToolTests: XCTestCase {
    private let toolsDirectoryEnvironmentKey = "HIZIP_RAR_TOOLS_DIR"
    private static let fixtureConfigURL = URL(fileURLWithPath: "/private/tmp/hizip-rar-test-fixture.json")

    func testArchiveEngineUsesRARHelperForPasswordAndSelectionExtraction() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("HiZipRarTests-\(UUID().uuidString)", isDirectory: true)
        let tools = root.appendingPathComponent("tools", isDirectory: true)
        let archive = root.appendingPathComponent("sample.rar")
        let destination = root.appendingPathComponent("output", isDirectory: true)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        try Data().write(to: archive)
        defer { try? FileManager.default.removeItem(at: root) }

        try writeTool(named: "lsar", to: tools, script: """
        #!/bin/sh
        password=''
        if [ "${2:-}" = "--password-stdin" ]; then
          read -r password
        fi
        if [ "$password" = "wrong" ]; then
          printf '%s\\n' '{"lsarContents":[],"lsarError":15}'
          exit 1
        fi
        if [ -z "$password" ]; then
          printf '%s\\n' 'This archive requires a password to unpack. Use the -p option to provide one.' >&2
          exit 2
        fi
        printf '%s\\n' '{"lsarContents":[{"XADIndex":0,"XADFileName":"Folder/note.txt","XADFileSize":5,"XADIsEncrypted":true}]}'
        """)
        try writeTool(named: "unar", to: tools, script: """
        #!/bin/sh
        destination=''
        while [ "$#" -gt 0 ]; do
          if [ "$1" = "-o" ]; then
            destination="$2"
            shift 2
          else
            shift
          fi
        done
        mkdir -p "$destination/Folder"
        printf 'hello' > "$destination/Folder/note.txt"
        """)

        try await withToolsDirectory(tools) {
            let engine = ArchiveEngine()

            do {
                _ = try await engine.listContents(of: archive)
                XCTFail("Expected a password-required error")
            } catch let error as HiZipError {
                XCTAssertEqual(error, .passwordRequired)
            }

            do {
                _ = try await engine.listContents(of: archive, password: "wrong")
                XCTFail("Expected a password-incorrect error")
            } catch let error as HiZipError {
                XCTAssertEqual(error, .passwordIncorrect)
            }

            let entries = try await engine.listContents(of: archive, password: "correct")
            XCTAssertEqual(entries.count, 1)
            XCTAssertEqual(entries.first?.path, "Folder/note.txt")
            XCTAssertTrue(entries.first?.isEncrypted == true)

            let extracted = try await engine.extract(
                archive,
                matching: ["Folder/note.txt"],
                to: destination,
                password: "correct",
                flattenSelectedPaths: true
            )
            XCTAssertEqual(extracted, 1)
            XCTAssertEqual(try String(contentsOf: destination.appendingPathComponent("note.txt")), "hello")
        }
    }

    func testExternalRARFixtureWhenConfigured() async throws {
        guard let fixture = fixture() else {
            throw XCTSkip("Set HIZIP_RAR_TEST_ARCHIVE and HIZIP_RAR_TEST_PASSWORD, or create /private/tmp/hizip-rar-test-fixture.json, to run the real RAR integration test.")
        }

        let archive = URL(fileURLWithPath: fixture.archivePath)
        let destination = FileManager.default.temporaryDirectory.appendingPathComponent("HiZipRARFixture-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: destination) }

        let engine = ArchiveEngine()
        let entries = try await engine.listContents(of: archive, password: fixture.password)
        guard let firstFile = entries.first(where: { !$0.isDirectory }) else {
            return XCTFail("Fixture did not contain a file entry")
        }
        XCTAssertTrue(firstFile.isEncrypted)

        let extracted = try await engine.extract(
            archive,
            matching: [firstFile.path],
            to: destination,
            password: fixture.password,
            flattenSelectedPaths: true
        )
        XCTAssertGreaterThanOrEqual(extracted, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent(firstFile.name).path))
    }

    private func writeTool(named name: String, to directory: URL, script: String) throws {
        let url = directory.appendingPathComponent(name)
        try Data(script.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    private func withToolsDirectory(_ directory: URL, _ body: () async throws -> Void) async throws {
        let previous = getenv(toolsDirectoryEnvironmentKey).map { String(cString: $0) }
        setenv(toolsDirectoryEnvironmentKey, directory.path, 1)
        defer {
            if let previous {
                setenv(toolsDirectoryEnvironmentKey, previous, 1)
            } else {
                unsetenv(toolsDirectoryEnvironmentKey)
            }
        }
        try await body()
    }

    private func fixture() -> RarFixture? {
        if let archivePath = ProcessInfo.processInfo.environment["HIZIP_RAR_TEST_ARCHIVE"],
           let password = ProcessInfo.processInfo.environment["HIZIP_RAR_TEST_PASSWORD"] {
            return RarFixture(archivePath: archivePath, password: password)
        }
        guard let data = try? Data(contentsOf: Self.fixtureConfigURL) else { return nil }
        return try? JSONDecoder().decode(RarFixture.self, from: data)
    }

    private struct RarFixture: Decodable {
        let archivePath: String
        let password: String
    }
}
