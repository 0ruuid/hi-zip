import Foundation
import Darwin
import Dispatch

struct RarArchiveTool {
    private static let passwordError = 0x000F
    private static let toolsDirectoryEnvironmentKey = "HIZIP_RAR_TOOLS_DIR"

    func listContents(of archiveURL: URL, password: String?, includeHidden: Bool) throws -> [ArchiveItem] {
        try entries(in: archiveURL, password: password)
            .filter { includeHidden || !$0.path.split(separator: "/").contains { $0.hasPrefix(".") } }
            .map {
                ArchiveItem(
                    path: $0.path,
                    size: $0.size,
                    mtime: $0.mtime,
                    isDirectory: $0.isDirectory,
                    isEncrypted: $0.isEncrypted
                )
            }
    }

    @discardableResult
    func extract(
        _ archiveURL: URL,
        matching paths: [String]?,
        to destination: URL,
        password: String?,
        progress: Progress?,
        skipJunkFiles: Bool,
        replaceTopLevelNames: Set<String>,
        flattenSelectedPaths: Bool
    ) throws -> Int {
        let entries = try entries(in: archiveURL, password: password)
        let selectedPaths = ArchivePath.normalizedSelection(paths, skipJunkFiles: skipJunkFiles)
        let selectedEntries = entries.filter { entry in
            (!skipJunkFiles || !ArchivePath.isJunk(entry.path))
                && (selectedPaths == nil || selectedPaths!.contains { ArchivePath.isSameOrDescendant(entry.path, of: $0) })
        }
        guard !selectedEntries.isEmpty else { return 0 }

        let stagingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(ArchiveTemporaryPurpose.rar.rawValue, isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: stagingDirectory) }
        try FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)

        let fileEntries = selectedEntries.filter { !$0.isDirectory }
        if !fileEntries.isEmpty {
            var arguments = ["-q", "-f", "-D", "-nr"]
            if password != nil {
                arguments.append("--password-stdin")
            }
            arguments += ["-i", "-o", stagingDirectory.path(percentEncoded: false), archiveURL.path(percentEncoded: false)]
            arguments += fileEntries.map { String($0.index) }
            try requireSuccess(run("unar", arguments: arguments, password: password), password: password)
        }

        let fileManager = FileManager.default
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)
        let resolvedDestination = destination.resolvingSymlinksInPath()
        let destinationPath = resolvedDestination.path(percentEncoded: false)
        for name in replaceTopLevelNames {
            let existing = resolvedDestination.appendingPathComponent(name, isDirectory: true)
            if fileManager.fileExists(atPath: existing.path(percentEncoded: false)) {
                try fileManager.removeItem(at: existing)
            }
        }

        var topLevelRenames: [String: String] = [:]
        func numbered(_ component: String, isDirectory: Bool, _ number: Int) -> String {
            guard !isDirectory else { return "\(component) \(number)" }
            let value = component as NSString
            let ext = value.pathExtension
            guard !ext.isEmpty, !component.hasPrefix(".") else { return "\(component) \(number)" }
            return "\(value.deletingPathExtension) \(number).\(ext)"
        }

        func mappedTopLevelComponent(_ component: String, isDirectory: Bool) -> String {
            if let existing = topLevelRenames[component] { return existing }
            var candidate = component
            if fileManager.fileExists(atPath: destinationPath + "/" + component) {
                var number = 2
                repeat {
                    candidate = numbered(component, isDirectory: isDirectory, number)
                    number += 1
                } while fileManager.fileExists(atPath: destinationPath + "/" + candidate)
            }
            topLevelRenames[component] = candidate
            return candidate
        }

        func outputPath(for entry: Entry) -> String {
            let relativePath = ArchivePath.relativeOutputPath(
                for: entry.path,
                selectedPaths: selectedPaths,
                flattenSelectedPaths: flattenSelectedPaths
            )
            guard let slash = relativePath.firstIndex(of: "/") else {
                return mappedTopLevelComponent(relativePath, isDirectory: entry.isDirectory)
            }
            let topLevel = String(relativePath.prefix(upTo: slash))
            return mappedTopLevelComponent(topLevel, isDirectory: true) + relativePath.suffix(from: slash)
        }

        for entry in selectedEntries {
            let outputURL = resolvedDestination.appendingPathComponent(outputPath(for: entry))
            if entry.isDirectory {
                try fileManager.createDirectory(at: outputURL, withIntermediateDirectories: true)
            } else {
                let sourceURL = stagingDirectory.appendingPathComponent(entry.path)
                guard fileManager.fileExists(atPath: sourceURL.path(percentEncoded: false)) else {
                    throw HiZipError.readFailed("RAR helper did not extract \(entry.path)")
                }
                try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fileManager.fileExists(atPath: outputURL.path(percentEncoded: false)) {
                    try fileManager.removeItem(at: outputURL)
                }
                try fileManager.moveItem(at: sourceURL, to: outputURL)
                progress?.completedUnitCount += entry.size
            }
        }
        return selectedEntries.count
    }

    private func entries(in archiveURL: URL, password: String?) throws -> [Entry] {
        var arguments = ["-json"]
        if password != nil {
            arguments.append("--password-stdin")
        }
        arguments.append(archiveURL.path(percentEncoded: false))
        let output = run("lsar", arguments: arguments, password: password)
        let listing = try? JSONDecoder().decode(Listing.self, from: output.stdout)
        if output.status != 0 || listing?.error != nil {
            throw error(from: output, listing: listing, hasPassword: password != nil)
        }
        return (listing?.contents ?? []).compactMap(Entry.init)
    }

    private func run(_ tool: String, arguments: [String], password: String? = nil) -> ToolOutput {
        let process = Process()
        let stdout = Pipe()
        let stderr = Pipe()
        let stdin = Pipe()
        process.executableURL = try? toolURL(named: tool)
        process.arguments = arguments
        process.standardInput = password == nil ? FileHandle.nullDevice : stdin
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            guard process.executableURL != nil else {
                return ToolOutput(status: -1, stdout: Data(), stderr: Data("RAR helper is unavailable".utf8))
            }
            try process.run()
            let captureGroup = DispatchGroup()
            let capturedStdout = CapturedData()
            let capturedStderr = CapturedData()
            captureGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                capturedStdout.set(stdout.fileHandleForReading.readDataToEndOfFile())
                captureGroup.leave()
            }
            captureGroup.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                capturedStderr.set(stderr.fileHandleForReading.readDataToEndOfFile())
                captureGroup.leave()
            }
            if let password {
                stdin.fileHandleForWriting.write(Data((password + "\n").utf8))
                try? stdin.fileHandleForWriting.close()
            }
            process.waitUntilExit()
            captureGroup.wait()
            return ToolOutput(
                status: process.terminationStatus,
                stdout: capturedStdout.value,
                stderr: capturedStderr.value
            )
        } catch {
            return ToolOutput(status: -1, stdout: Data(), stderr: Data(error.localizedDescription.utf8))
        }
    }

    private func toolURL(named name: String) throws -> URL {
        let fileManager = FileManager.default
        let roots = [
            getenv(Self.toolsDirectoryEnvironmentKey).map { URL(fileURLWithPath: String(cString: $0)) },
            Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/RarTools", isDirectory: true)
        ].compactMap { $0 }
        for root in roots {
            let candidate = root.appendingPathComponent(name, isDirectory: false)
            if fileManager.isExecutableFile(atPath: candidate.path(percentEncoded: false)) {
                return candidate
            }
        }
        throw HiZipError.readFailed("RAR helper is unavailable")
    }

    private func requireSuccess(_ output: ToolOutput, password: String?) throws {
        guard output.status == 0 else {
            throw error(from: output, listing: nil, hasPassword: password != nil)
        }
    }

    private func error(from output: ToolOutput, listing: Listing?, hasPassword: Bool) -> HiZipError {
        if listing?.error == Self.passwordError {
            return hasPassword ? .passwordIncorrect : .passwordRequired
        }
        let message = String(data: output.stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lower = message.lowercased()
        if lower.contains("requires a password") || lower.contains("password required") {
            return .passwordRequired
        }
        if lower.contains("password") {
            return hasPassword ? .passwordIncorrect : .passwordRequired
        }
        return .readFailed(message.isEmpty ? "RAR helper failed (exit \(output.status))" : message)
    }

    private struct ToolOutput {
        let status: Int32
        let stdout: Data
        let stderr: Data
    }

    private final class CapturedData: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()

        func set(_ data: Data) {
            lock.lock()
            self.data = data
            lock.unlock()
        }

        var value: Data {
            lock.lock()
            defer { lock.unlock() }
            return data
        }
    }

    private struct Listing: Decodable {
        let contents: [ListingEntry]
        let error: Int?

        enum CodingKeys: String, CodingKey {
            case contents = "lsarContents"
            case error = "lsarError"
        }
    }

    private struct ListingEntry: Decodable {
        let index: Int
        let path: String
        let size: Int64?
        let modificationDate: String?
        let isDirectory: Bool?
        let isEncrypted: Bool?

        enum CodingKeys: String, CodingKey {
            case index = "XADIndex"
            case path = "XADFileName"
            case size = "XADFileSize"
            case modificationDate = "XADLastModificationDate"
            case isDirectory = "XADIsDirectory"
            case isEncrypted = "XADIsEncrypted"
        }
    }

    private struct Entry {
        let index: Int
        let path: String
        let size: Int64
        let mtime: Date?
        let isDirectory: Bool
        let isEncrypted: Bool

        init?(_ entry: ListingEntry) {
            guard let path = ArchivePath.normalize(entry.path) else { return nil }
            self.index = entry.index
            self.path = path
            self.size = entry.size ?? 0
            self.mtime = Self.dateFormatter.date(from: entry.modificationDate ?? "")
            self.isDirectory = entry.isDirectory ?? entry.path.hasSuffix("/")
            self.isEncrypted = entry.isEncrypted ?? false
        }

        private static let dateFormatter: DateFormatter = {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
            return formatter
        }()
    }
}
