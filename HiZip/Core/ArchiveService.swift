import Foundation

enum ArchiveTemporaryPurpose: String, CaseIterable {
    case preview = "HiZip-Preview"
    case open = "HiZip-Open"
    case editable = "Archive Edits"
    case promise = "HiZip-Promise"
    case rar = "HiZip-RAR"
}

struct TemporaryExtraction {
    let directory: URL
    let file: URL
}

actor ArchiveService {
    private static let engine = ArchiveEngine()

    func listContents(of url: URL, password: String? = nil, includeHidden: Bool = true) async throws -> [ArchiveItem] {
        do {
            let entries = try await Self.engine.listContents(of: url, password: password, includeHidden: includeHidden)
            HiZipLogger.archive.notice("operation=list status=success entries=\(entries.count, privacy: .public)")
            return entries
        } catch {
            HiZipLogger.failure(error, operation: "list")
            throw error
        }
    }

    @discardableResult
    func extract(_ archiveURL: URL, matching paths: [String]?, to destination: URL, password: String? = nil, progress: Progress? = nil, skipJunkFiles: Bool = true, replaceTopLevelNames: Set<String> = [], flattenSelectedPaths: Bool = false) async throws -> Int {
        do {
            let count = try await Self.engine.extract(archiveURL, matching: paths, to: destination, password: password, progress: progress, skipJunkFiles: skipJunkFiles, replaceTopLevelNames: replaceTopLevelNames, flattenSelectedPaths: flattenSelectedPaths)
            HiZipLogger.archive.notice("operation=extract status=success entries=\(count, privacy: .public)")
            return count
        } catch {
            HiZipLogger.failure(error, operation: "extract")
            throw error
        }
    }

    @discardableResult
    func createArchive(from sources: [ArchiveSource], to destination: URL, progress: Progress? = nil, password: String? = nil, compressionLevel: Int? = nil, filter: CompressionFilter = CompressionFilter()) async throws -> Int {
        do {
            let count = try await Self.engine.createArchive(from: sources, to: destination, progress: progress, password: password, compressionLevel: compressionLevel, filter: filter)
            HiZipLogger.archive.notice("operation=create status=success entries=\(count, privacy: .public)")
            return count
        } catch {
            HiZipLogger.failure(error, operation: "create")
            throw error
        }
    }

    func editArchive(_ url: URL, revision: ArchiveRevision, edit: ArchiveEdit) async throws -> (entries: [ArchiveItem], revision: ArchiveRevision) {
        try await Self.engine.editArchive(url, revision: revision, edit: edit)
    }

    // Export the draft tree, including folders that do not exist on disk yet.
    func exportDraftItem(_ source: ArchiveSource, to destination: URL) throws {
        try Self.copyDraftItem(source, to: destination)
    }

    private static func copyDraftItem(_ source: ArchiveSource, to destination: URL) throws {
        let fm = FileManager.default
        if let url = source.url, source.children == nil {
            try fm.copyItem(at: url, to: destination)
        } else {
            try fm.createDirectory(at: destination, withIntermediateDirectories: false)
            for child in source.children ?? [] {
                let name = try ArchiveEditPlan.validName(child.name)
                try copyDraftItem(child, to: destination.appendingPathComponent(name))
            }
        }
    }

    func extractTemporaryFile(from archiveURL: URL, path: String, purpose: ArchiveTemporaryPurpose, password: String? = nil, flattenSelectedPaths: Bool = false) async throws -> TemporaryExtraction {
        let base: URL
        if purpose == .editable {
            // Keep recoverable copies out of temporary-directory cleanup.
            base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                               appropriateFor: nil, create: true).appendingPathComponent("HiZip", isDirectory: true)
        } else {
            base = FileManager.default.temporaryDirectory
        }
        let directory = base.appendingPathComponent(purpose.rawValue, isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            _ = try await extract(archiveURL, matching: [path], to: directory, password: password, skipJunkFiles: purpose != .editable, flattenSelectedPaths: flattenSelectedPaths)
            let filePath = flattenSelectedPaths ? URL(fileURLWithPath: path).lastPathComponent : path
            return TemporaryExtraction(directory: directory, file: directory.appendingPathComponent(filePath))
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
}
