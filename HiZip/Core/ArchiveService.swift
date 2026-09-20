import Foundation

enum ArchiveTemporaryPurpose: String, CaseIterable {
    case preview = "HiZip-Preview"
    case open = "HiZip-Open"
    case promise = "HiZip-Promise"
    case rar = "HiZip-RAR"
}

struct TemporaryExtraction {
    let directory: URL
    let file: URL
}

actor ArchiveService {
    private let engine = ArchiveEngine()

    func listContents(of url: URL, password: String? = nil, includeHidden: Bool = true) async throws -> [ArchiveItem] {
        do {
            let entries = try await engine.listContents(of: url, password: password, includeHidden: includeHidden)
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
            let count = try await engine.extract(archiveURL, matching: paths, to: destination, password: password, progress: progress, skipJunkFiles: skipJunkFiles, replaceTopLevelNames: replaceTopLevelNames, flattenSelectedPaths: flattenSelectedPaths)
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
            let count = try await engine.createArchive(from: sources, to: destination, progress: progress, password: password, compressionLevel: compressionLevel, filter: filter)
            HiZipLogger.archive.notice("operation=create status=success entries=\(count, privacy: .public)")
            return count
        } catch {
            HiZipLogger.failure(error, operation: "create")
            throw error
        }
    }

    func extractTemporaryFile(from archiveURL: URL, path: String, purpose: ArchiveTemporaryPurpose, password: String? = nil, flattenSelectedPaths: Bool = false) async throws -> TemporaryExtraction {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(purpose.rawValue, isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            _ = try await extract(archiveURL, matching: [path], to: directory, password: password, flattenSelectedPaths: flattenSelectedPaths)
            let filePath = flattenSelectedPaths ? URL(fileURLWithPath: path).lastPathComponent : path
            return TemporaryExtraction(directory: directory, file: directory.appendingPathComponent(filePath))
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }
}
