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

    func testEditsKeepFormatsAndBundlesWhole() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("HiZipEdit-\(UUID().uuidString)")
        let app = root.appendingPathComponent("Demo.app")
        let bin = app.appendingPathComponent("Contents/MacOS/demo")
        try fm.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try Data("sample executable".utf8).write(to: bin)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin.path)
        try fm.createSymbolicLink(atPath: app.appendingPathComponent("Contents/alias").path, withDestinationPath: "MacOS/demo")
        let source = root.appendingPathComponent("note.txt")
        try Data("unchanged text".utf8).write(to: source)
        let engine = ArchiveEngine()
        for suffix in ["zip", "7z", "tar", "tgz", "tbz2", "txz"] {
            let archive = root.appendingPathComponent("edit.\(suffix)")
            _ = try await engine.createArchive(from: [ArchiveSource(name: "note.txt", url: source),
                                                        ArchiveSource(directory: "folder", children: [])], to: archive)
            let added = try await engine.editArchive(archive, revision: ArchiveRevision(archive), edit: .add([app], into: "folder"))
            let bundle = try XCTUnwrap(ArchiveItem.buildTree(from: added.entries).first { $0.name == "folder" }?.children?.first)
            XCTAssertEqual(bundle.path, "folder/Demo.app")
            XCTAssertFalse(bundle.isFolder)
            XCTAssertNil(bundle.children)
            XCTAssertEqual(bundle.packageType?.identifier, "com.apple.application-bundle")
            _ = try await engine.editArchive(archive, revision: added.revision, edit: .move([bundle.path], into: nil))
            _ = try await engine.editArchive(archive, revision: ArchiveRevision(archive), edit: .rename("Demo.app", to: "Renamed.app"))
            let deleted = try await engine.editArchive(archive, revision: ArchiveRevision(archive), edit: .delete(["folder"]))
            XCTAssertFalse(deleted.entries.contains { $0.path == "folder" })
            let extraction = root.appendingPathComponent("out-\(suffix)")
            _ = try await engine.extract(archive, matching: nil, to: extraction)
            let output = extraction.appendingPathComponent("Renamed.app/Contents/MacOS/demo")
            XCTAssertEqual(try Data(contentsOf: output), try Data(contentsOf: bin), suffix)
            XCTAssertEqual(try fm.attributesOfItem(atPath: output.path)[.posixPermissions] as? Int, 0o755, suffix)
            XCTAssertEqual(try fm.destinationOfSymbolicLink(atPath: extraction.appendingPathComponent("Renamed.app/Contents/alias").path), "MacOS/demo", suffix)
            XCTAssertEqual(try Data(contentsOf: extraction.appendingPathComponent("note.txt")), try Data(contentsOf: source), suffix)
        }
    }

    func testFailedEditsLeaveOriginalArchiveUnchanged() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("HiZipEdit-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let archive = root.appendingPathComponent("archive.zip")
        let sample = root.appendingPathComponent("sample.txt")
        try Data("do not overwrite".utf8).write(to: sample)
        let engine = ArchiveEngine()
        _ = try await engine.createArchive(from: [ArchiveSource(name: "sample.txt", url: sample),
                                                        ArchiveSource(name: ".hidden.txt", url: sample),
                                                        ArchiveSource(directory: "folder", children: [ArchiveSource(directory: "nested", children: [])])], to: archive)
        let before = try Data(contentsOf: archive)
        let revision = try ArchiveRevision(archive)
        for edit: ArchiveEdit in [.rename("sample.txt", to: ".hidden.txt"), .rename("sample.txt", to: "../new"),
                                  .move(["folder"], into: "folder/nested"),
                                  .add([root.appendingPathComponent("does-not-exist.txt")], into: nil),
                                  .add([root], into: nil)] {
            do {
                _ = try await engine.editArchive(archive, revision: revision, edit: edit)
                XCTFail("Invalid edit unexpectedly succeeded: \(edit)")
            } catch {
                XCTAssertEqual(try Data(contentsOf: archive), before)
                XCTAssertEqual(try ArchiveRevision(archive), revision)
            }
        }
        let encrypted = root.appendingPathComponent("encrypted.zip")
        _ = try await engine.createArchive(from: [ArchiveSource(name: "sample.txt", url: sample)], to: encrypted, password: "local-test")
        let original = try Data(contentsOf: encrypted)
        do {
            _ = try await engine.editArchive(encrypted, revision: ArchiveRevision(encrypted), edit: .delete(["sample.txt"]))
            XCTFail("Encrypted archives must stay read-only")
        } catch ArchiveEditError.readOnly {
            XCTAssertEqual(try Data(contentsOf: encrypted), original)
        }
        _ = try await engine.editArchive(archive, revision: revision, edit: .rename("sample.txt", to: "new.txt"))
        do {
            _ = try await engine.editArchive(archive, revision: revision, edit: .delete(["new.txt"]))
            XCTFail("An editor using a stale revision must not overwrite it")
        } catch ArchiveEditError.changed {}
    }

    func testAddingToEmptyZIPAfterDeletingLastEntry() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("HiZipEdit-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let archive = root.appendingPathComponent("archive.zip")
        let source = root.appendingPathComponent("file.txt")
        try Data("test".utf8).write(to: source)
        let engine = ArchiveEngine()
        _ = try await engine.createArchive(from: [ArchiveSource(name: "file.txt", url: source)], to: archive)
        let empty = try await engine.editArchive(archive, revision: ArchiveRevision(archive), edit: .delete(["file.txt"]))
        XCTAssertTrue(empty.entries.isEmpty)
        let updated = try await engine.editArchive(archive, revision: ArchiveRevision(archive), edit: .add([source], into: nil))
        XCTAssertEqual(updated.entries.map(\.path), ["file.txt"])
    }

    func testZIPRewriteKeepsAppleDoubleWithRenamedMember() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("HiZipAppleDouble-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let archive = root.appendingPathComponent("archive.zip")
        let source = root.appendingPathComponent("source")
        try Data("metadata payload".utf8).write(to: source)
        let engine = ArchiveEngine()
        _ = try await engine.createArchive(from: [ArchiveSource(name: "original.txt", url: source),
                                                        ArchiveSource(directory: "__MACOSX", children: [ArchiveSource(name: "._original.txt", url: source)])], to: archive)
        _ = try await engine.editArchive(archive, revision: ArchiveRevision(archive), edit: .rename("original.txt", to: "renamed.txt"))
        let raw = try await engine.listContents(of: archive, editing: true)
        XCTAssertTrue(raw.contains { $0.path == "__MACOSX/._renamed.txt" })
        XCTAssertFalse(raw.contains { $0.path == "__MACOSX/._original.txt" })
    }

    @MainActor
    func testExternalSaveWritesBackOriginalMemberAndStopsOnArchiveConflict() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("HiZipWriteback-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let archive = root.appendingPathComponent("archive.zip")
        let source = root.appendingPathComponent("source.txt")
        try Data("before".utf8).write(to: source)
        try fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: source.path)
        let engine = ArchiveEngine()
        _ = try await engine.createArchive(from: [ArchiveSource(name: "notes/report.txt", url: source),
                                                        ArchiveSource(name: "unchanged.txt", url: source)], to: archive)
        let revision = try ArchiveRevision(archive)
        let working = root.appendingPathComponent("report.txt")
        try fm.copyItem(at: source, to: working)
        let copy = try ArchiveWorkingCopy(archive: archive, path: "notes/report.txt", file: working, archiveRevision: revision)
        let first = expectation(description: "external editor's atomic save is written to the archive")
        let conflict = expectation(description: "an external archive change blocks write-back")
        copy.start { copy, saved in
            do {
                let result = try await engine.editArchive(copy.archive, revision: copy.archiveRevision,
                                                          edit: .replaceContents(copy.path, with: copy.file, revision: saved))
                copy.archiveRevision = result.revision
                first.fulfill()
                return true
            } catch ArchiveEditError.changed {
                copy.stop()
                conflict.fulfill()
                return false
            } catch {
                XCTFail("Unexpected write-back failure: \(error)")
                copy.stop()
                return false
            }
        }
        defer { copy.stop() }
        try Data("after saving longer text".utf8).write(to: working, options: .atomic)
        await fulfillment(of: [first], timeout: 5)
        let extraction = root.appendingPathComponent("out")
        _ = try await engine.extract(archive, matching: nil, to: extraction)
        let output = extraction.appendingPathComponent("notes/report.txt")
        XCTAssertEqual(try Data(contentsOf: output), Data("after saving longer text".utf8))
        XCTAssertEqual(try fm.attributesOfItem(atPath: output.path)[.posixPermissions] as? Int, 0o640)
        XCTAssertEqual(try Data(contentsOf: extraction.appendingPathComponent("unchanged.txt")), Data("before".utf8))

        _ = try await engine.editArchive(archive, revision: ArchiveRevision(archive), edit: .rename("unchanged.txt", to: "moved.txt"))
        let externallyChanged = try Data(contentsOf: archive)
        try Data("retained edit".utf8).write(to: working, options: .atomic)
        await fulfillment(of: [conflict], timeout: 5)
        XCTAssertEqual(try Data(contentsOf: archive), externallyChanged)
        XCTAssertEqual(try Data(contentsOf: working), Data("retained edit".utf8))
    }

    func testNewDirectoriesInArchivePersistAndRejectConflicts() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("HiZipFolders-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("payload.txt")
        try Data("payload".utf8).write(to: file)
        let engine = ArchiveEngine()
        for suffix in ["zip", "7z", "tar", "tgz", "tbz2", "txz"] {
            let archive = root.appendingPathComponent("archive.\(suffix)")
            _ = try await engine.createArchive(from: [ArchiveSource(name: "implied/payload.txt", url: file),
                                                        ArchiveSource(name: "Bundle.app/Contents/payload.txt", url: file)], to: archive)
            let top = try await engine.editArchive(archive, revision: ArchiveRevision(archive), edit: .newFolder("Folder"))
            let nested = try await engine.editArchive(archive, revision: top.revision, edit: .newFolder("implied/New Folder"))
            XCTAssertTrue(nested.entries.contains { $0.path == "Folder" && $0.isDirectory }, suffix)
            XCTAssertTrue(nested.entries.contains { $0.path == "implied/New Folder" && $0.isDirectory }, suffix)
            let contents = try Data(contentsOf: archive)
            for path in ["folder", "implied/payload.txt", "missing/New Folder", "Bundle.app/New Folder", "../New Folder"] {
                do {
                    _ = try await engine.editArchive(archive, revision: nested.revision, edit: .newFolder(path))
                    XCTFail("Unexpectedly created \(path) in \(suffix)")
                } catch {
                    XCTAssertEqual(try Data(contentsOf: archive), contents)
                }
            }
        }
    }

    func testDraftItemExportsEditedTreeWithoutRenamingOriginals() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("HiZipDraftExport-\(UUID().uuidString)")
        let input = root.appendingPathComponent("input")
        try fm.createDirectory(at: input, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = input.appendingPathComponent("original.txt")
        let data = Data("draft source".utf8)
        try data.write(to: file)
        let draft = ArchiveSource(name: "Draft", url: input, children: [ArchiveSource(name: "renamed.txt", url: file),
                                                                      ArchiveSource(directory: "Empty", children: [])])
        let output = root.appendingPathComponent("exported")
        try await ArchiveService().exportDraftItem(draft, to: output)
        XCTAssertEqual(try Data(contentsOf: output.appendingPathComponent("renamed.txt")), data)
        XCTAssertEqual(try Data(contentsOf: file), data)
        XCTAssertTrue(try output.appendingPathComponent("Empty").resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true)
        XCTAssertFalse(fm.fileExists(atPath: output.appendingPathComponent("original.txt").path))
    }
}
