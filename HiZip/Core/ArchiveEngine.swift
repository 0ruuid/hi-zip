import Foundation
import Darwin

struct ArchiveSource {
    let name: String
    let url: URL?
    let children: [ArchiveSource]?

    init(name: String, url: URL, children: [ArchiveSource]? = nil) {
        self.name = name
        self.url = url
        self.children = children
    }

    init(directory name: String, children: [ArchiveSource]) {
        self.name = name
        self.url = nil
        self.children = children
    }
}

struct CompressionFilter {
    var skipTemp = false
    var skipVCS = false
    var skipHidden = false

    func skips(_ name: String) -> Bool {
        if skipHidden && name.hasPrefix(".") { return true }
        if skipVCS && (name == ".git" || name == ".svn") { return true }
        if skipTemp {
            let lower = name.lowercased()
            if lower == ".ds_store" || lower == "thumbs.db" || lower == "desktop.ini" || lower == "__macosx" || name.hasSuffix("~") {
                return true
            }
        }
        return false
    }
}

actor ArchiveEngine {
    private let rarTool = RarArchiveTool()

    func listContents(of url: URL, password: String? = nil, includeHidden: Bool = true) throws -> [ArchiveItem] {
        if ArchiveFormat.matching(url: url) == .rar {
            return try rarTool.listContents(of: url, password: password, includeHidden: includeHidden)
        }
        guard let archive = try openArchive(url, password: password) else { throw HiZipError.cannotCreate }
        defer { archive_read_free(archive) }

        var entries: [ArchiveItem] = []
        var entry: OpaquePointer?
        while true {
            let status = archive_read_next_header(archive, &entry)
            if status == ARCHIVE_EOF { break }
            guard status == ARCHIVE_OK || status == ARCHIVE_WARN, let entry else {
                throw readFailure(archive, hasPassword: password != nil)
            }

            let rawPath = decodePathname(of: entry)
            let isDir = rawPath.hasSuffix("/") || archive_entry_filetype(entry) == 0o040000
            guard let path = ArchivePath.normalize(rawPath) else { continue }

            if !includeHidden && path.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }

            let size = isDir ? Int64(0) : archive_entry_size(entry)
            let mtimeRaw = archive_entry_mtime(entry)
            let mtime = mtimeRaw > 0 ? Date(timeIntervalSince1970: TimeInterval(mtimeRaw)) : nil
            let isEncrypted = !isDir && archive_entry_is_encrypted(entry) != 0

            entries.append(ArchiveItem(path: path, size: size, mtime: mtime, isDirectory: isDir, isEncrypted: isEncrypted))
        }
        return entries
    }

    @discardableResult
    func extract(_ archiveURL: URL, matching paths: [String]?, to destination: URL, password: String? = nil, progress: Progress? = nil, skipJunkFiles: Bool = true, replaceTopLevelNames: Set<String> = [], flattenSelectedPaths: Bool = false) throws -> Int {
        if ArchiveFormat.matching(url: archiveURL) == .rar {
            return try rarTool.extract(
                archiveURL,
                matching: paths,
                to: destination,
                password: password,
                progress: progress,
                skipJunkFiles: skipJunkFiles,
                replaceTopLevelNames: replaceTopLevelNames,
                flattenSelectedPaths: flattenSelectedPaths
            )
        }
        guard let archive = try openArchive(archiveURL, password: password) else { throw HiZipError.cannotCreate }
        defer { archive_read_free(archive) }

        guard let writer = archive_write_disk_new() else { throw HiZipError.cannotCreate }
        defer { archive_write_free(writer) }
        let options = ARCHIVE_EXTRACT_TIME | ARCHIVE_EXTRACT_PERM | ARCHIVE_EXTRACT_SECURE_NODOTDOT | ARCHIVE_EXTRACT_SECURE_SYMLINKS
        archive_write_disk_set_options(writer, options)
        archive_write_disk_set_standard_lookup(writer)

        let selectedPaths = ArchivePath.normalizedSelection(paths, skipJunkFiles: skipJunkFiles)
        func isWanted(_ path: String) -> Bool {
            guard let selectedPaths else { return true }
            if selectedPaths.contains(path) { return true }
            return selectedPaths.contains { path.hasPrefix($0 + "/") }
        }

        var extracted = 0
        var extractedTopLevels: Set<String> = []
        var entry: OpaquePointer?
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        var realBuf = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(destination.path(percentEncoded: false), &realBuf) != nil else {
            throw HiZipError.openFailed(AppSettings.shared.tr("error.resolve_path"))
        }
        let destBase = String(cString: realBuf)
        let fm = FileManager.default
        for name in replaceTopLevelNames {
            let existing = URL(fileURLWithPath: destBase, isDirectory: true).appendingPathComponent(name, isDirectory: true)
            if fm.fileExists(atPath: existing.path(percentEncoded: false)) {
                try fm.removeItem(at: existing)
            }
        }
        var topLevelRenames: [String: String] = [:]

        func numbered(_ component: String, isDir: Bool, _ n: Int) -> String {
            if isDir { return "\(component) \(n)" }
            let ns = component as NSString
            let ext = ns.pathExtension
            guard !ext.isEmpty, !component.hasPrefix(".") else { return "\(component) \(n)" }
            return "\(ns.deletingPathExtension) \(n).\(ext)"
        }

        func mappedComponent(_ component: String, isDir: Bool) -> String {
            if let mapped = topLevelRenames[component] { return mapped }
            var candidate = component
            if fm.fileExists(atPath: destBase + "/" + component) {
                var n = 2
                repeat {
                    candidate = numbered(component, isDir: isDir, n)
                    n += 1
                } while fm.fileExists(atPath: destBase + "/" + candidate)
            }
            topLevelRenames[component] = candidate
            return candidate
        }

        func outputPath(for path: String, isDir: Bool) -> String {
            let relativePath: String
            if flattenSelectedPaths,
               let selectedPaths,
               let selectedPath = selectedPaths.first(where: { path == $0 || path.hasPrefix($0 + "/") }),
               let name = selectedPath.split(separator: "/").last {
                let suffix = path == selectedPath ? "" : String(path.dropFirst(selectedPath.count + 1))
                relativePath = String(name) + (suffix.isEmpty ? "" : "/" + suffix)
            } else {
                relativePath = path
            }
            guard let slash = relativePath.firstIndex(of: "/") else {
                return mappedComponent(relativePath, isDir: isDir)
            }
            let component = String(relativePath.prefix(upTo: slash))
            return mappedComponent(component, isDir: true) + relativePath.suffix(from: slash)
        }

        while true {
            let status = archive_read_next_header(archive, &entry)
            if status == ARCHIVE_EOF { break }
            guard status == ARCHIVE_OK || status == ARCHIVE_WARN, let entry else {
                throw readFailure(archive, hasPassword: password != nil)
            }

            let rawPath = decodePathname(of: entry)
            let isDir = rawPath.hasSuffix("/") || archive_entry_filetype(entry) == 0o040000
            guard let path = ArchivePath.normalize(rawPath) else { continue }
            guard !path.isEmpty, isWanted(path) else { continue }
            if skipJunkFiles && ArchivePath.isJunk(path) { continue }

            let relativeOutput = ArchivePath.relativeOutputPath(for: path, selectedPaths: selectedPaths, flattenSelectedPaths: flattenSelectedPaths)
            let output = outputPath(for: relativeOutput, isDir: isDir)
            if let first = ArchivePath.topLevelComponent(of: output) {
                extractedTopLevels.insert(first)
            }
            archive_entry_set_pathname(entry, destBase + "/" + output)
            let writeStatus = archive_write_header(writer, entry)
            guard writeStatus >= ARCHIVE_WARN else {
                throw HiZipError.readFailed(String(cString: archive_error_string(writer)))
            }
            if !isDir && writeStatus == ARCHIVE_OK {
                var buffer: UnsafeRawPointer?
                var size = 0
                var offset: Int64 = 0
                while true {
                    let r = archive_read_data_block(archive, &buffer, &size, &offset)
                    if r == ARCHIVE_EOF { break }
                    guard r == ARCHIVE_OK else { throw readFailure(archive, hasPassword: password != nil) }
                    guard archive_write_data_block(writer, buffer, size, offset) >= ARCHIVE_WARN else {
                        throw HiZipError.readFailed(String(cString: archive_error_string(writer)))
                    }
                    progress?.completedUnitCount += Int64(size)
                }
            }
            extracted += 1
        }
        archive_write_close(writer)
        for name in extractedTopLevels {
            stripQuarantine(at: URL(fileURLWithPath: destBase + "/" + name))
        }
        return extracted
    }

    // MARK: - Create

    @discardableResult
    func createArchive(from sources: [ArchiveSource], to destination: URL, progress: Progress? = nil, password: String? = nil, compressionLevel: Int? = nil, filter: CompressionFilter = CompressionFilter()) throws -> Int {
        guard let writer = archive_write_new() else { throw HiZipError.cannotCreate }
        defer { archive_write_free(writer) }

        let name = destination.lastPathComponent.lowercased()
        let ext = destination.pathExtension.lowercased()
        let level = compressionLevel.map(String.init)
        if ext == "zip" {
            archive_write_set_format_zip(writer)
            archive_write_set_format_option(writer, "zip", "hdrcharset", "UTF-8")
            if let level {
                archive_write_set_format_option(writer, "zip", "compression-level", level)
            }
            if let password, !password.isEmpty {
                archive_write_set_passphrase(writer, password)
                archive_write_set_format_option(writer, "zip", "encryption", "aes256")
            }
        } else if ext == "7z" {
            archive_write_set_format_7zip(writer)
            if let level {
                archive_write_set_format_option(writer, "7zip", "compression-level", level)
            }
        } else {
            archive_write_set_format_pax_restricted(writer)
            if name.hasSuffix(".tar.gz") || ext == "tgz" {
                archive_write_add_filter_gzip(writer)
                if let level {
                    archive_write_set_filter_option(writer, "gzip", "compression-level", level)
                }
            } else if name.hasSuffix(".tar.bz2") || ext == "tbz2" {
                archive_write_add_filter_bzip2(writer)
                if let level {
                    archive_write_set_filter_option(writer, "bzip2", "compression-level", level)
                }
            } else if name.hasSuffix(".tar.xz") || ext == "txz" {
                archive_write_add_filter_xz(writer)
                if let level {
                    archive_write_set_filter_option(writer, "xz", "compression-level", level)
                }
            }
        }
        guard archive_write_open_filename(writer, destination.path(percentEncoded: false)) == ARCHIVE_OK else {
            throw HiZipError.openFailed(errorString(writer))
        }

        var written = 0
        for source in sources {
            written += try writeSource(writer: writer, source: source, prefix: "", progress: progress, filter: filter)
        }
        archive_write_close(writer)
        stripQuarantine(at: destination)
        return written
    }

    private func stripQuarantine(at url: URL) {
        let fm = FileManager.default
        let root = url.path(percentEncoded: false)
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: root, isDirectory: &isDir) else { return }
        removexattr(root, "com.apple.quarantine", 0)
        guard isDir.boolValue else { return }
        guard let enumerator = fm.enumerator(atPath: root) else { return }
        while let relative = enumerator.nextObject() as? String {
            removexattr(root + "/" + relative, "com.apple.quarantine", 0)
        }
    }

    private func writeSource(writer: OpaquePointer?, source: ArchiveSource, prefix: String, progress: Progress?, filter: CompressionFilter) throws -> Int {
        guard !filter.skips(source.name) else { return 0 }
        let arcname = prefix + source.name
        if let url = source.url {
            let resolved = url.resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: resolved.path(percentEncoded: false), isDirectory: &isDir) else { return 0 }
            if !isDir.boolValue {
                try writeEntry(writer: writer, file: resolved, arcname: arcname, isDir: false, progress: progress)
                return 1
            }
            guard let children = source.children else {
                return try writeDiskDirectory(writer: writer, dir: resolved, arcname: arcname, progress: progress, filter: filter)
            }
            try writeEntry(writer: writer, file: resolved, arcname: arcname + "/", isDir: true, progress: progress)
            var written = 1
            for child in children {
                written += try writeSource(writer: writer, source: child, prefix: arcname + "/", progress: progress, filter: filter)
            }
            return written
        }
        try writeEntry(writer: writer, file: nil, arcname: arcname + "/", isDir: true, progress: progress)
        var written = 1
        for child in source.children ?? [] {
            written += try writeSource(writer: writer, source: child, prefix: arcname + "/", progress: progress, filter: filter)
        }
        return written
    }

    private func writeDiskDirectory(writer: OpaquePointer?, dir: URL, arcname: String, progress: Progress?, filter: CompressionFilter) throws -> Int {
        let fm = FileManager.default
        let dirPath = dir.path(percentEncoded: false)
        try writeEntry(writer: writer, file: dir, arcname: arcname + "/", isDir: true, progress: progress)
        var written = 1
        guard let enumerator = fm.enumerator(atPath: dirPath) else { return written }
        for case let relative as String in enumerator {
            guard !relative.isEmpty else { continue }
            let fileURL = dir.appendingPathComponent(relative)
            let values = try fileURL.resourceValues(forKeys: [.isDirectoryKey])
            let childIsDir = values.isDirectory ?? false
            if filter.skips(fileURL.lastPathComponent) {
                if childIsDir { enumerator.skipDescendants() }
                continue
            }
            let childArcname = arcname + "/" + relative + (childIsDir ? "/" : "")
            try writeEntry(writer: writer, file: fileURL, arcname: childArcname, isDir: childIsDir, progress: progress)
            written += 1
        }
        return written
    }

    private func writeEntry(writer: OpaquePointer?, file: URL?, arcname: String, isDir: Bool, progress: Progress?) throws {
        guard let entry = archive_entry_new() else { throw HiZipError.cannotCreate }
        defer { archive_entry_free(entry) }
        archive_entry_set_pathname(entry, arcname)

        let attrs = try file.map { try FileManager.default.attributesOfItem(atPath: $0.path(percentEncoded: false)) }
        let posix = (attrs?[.posixPermissions] as? Int).map { UInt16($0 & 0o777) }
        if isDir {
            archive_entry_set_filetype(entry, UInt32(0o040000))
            archive_entry_set_perm(entry, posix ?? 0o755)
            archive_entry_set_size(entry, 0)
        } else {
            archive_entry_set_filetype(entry, UInt32(0o100000))
            archive_entry_set_perm(entry, posix ?? 0o644)
            archive_entry_set_size(entry, Int64((attrs?[.size] as? Int) ?? 0))
        }
        if let mtime = attrs?[.modificationDate] as? Date {
            archive_entry_set_mtime(entry, Int(mtime.timeIntervalSince1970), 0)
        } else {
            archive_entry_set_mtime(entry, Int(Date().timeIntervalSince1970), 0)
        }

        guard archive_write_header(writer, entry) >= ARCHIVE_WARN else {
            throw HiZipError.readFailed(errorString(writer))
        }
        guard !isDir, let file, (attrs?[.size] as? Int ?? 0) > 0 else { return }

        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        while true {
            let chunk = handle.readData(ofLength: 1 << 20)
            if chunk.isEmpty { break }
            let result = chunk.withUnsafeBytes { ptr -> Int in
                guard let base = ptr.baseAddress else { return 0 }
                return archive_write_data(writer, base, ptr.count)
            }
            guard result >= 0 else { throw HiZipError.readFailed(errorString(writer)) }
            progress?.completedUnitCount += Int64(chunk.count)
        }
    }

    private func openArchive(_ url: URL, password: String?) throws -> OpaquePointer? {
        guard let archive = archive_read_new() else { return nil }
        archive_read_support_filter_all(archive)
        archive_read_support_format_all(archive)
        if let password {
            archive_read_add_passphrase(archive, password)
        }
        guard archive_read_open_filename(archive, url.path(percentEncoded: false), 10240) == ARCHIVE_OK else {
            let err = archive_errno(archive)
            let message = "\(errorString(archive)) [errno \(err): \(String(cString: strerror(err)))]"
            archive_read_free(archive)
            throw HiZipError.openFailed(message)
        }
        return archive
    }

    private func readFailure(_ archive: OpaquePointer?, hasPassword: Bool) -> HiZipError {
        let message = errorString(archive)
        let lower = message.lowercased()
        if lower.contains("encryption") && lower.contains("not supported") {
            return .readFailed(message)
        }
        if lower.contains("passphrase") || lower.contains("password") {
            return hasPassword ? .passwordIncorrect : .passwordRequired
        }
        return .readFailed(message)
    }

    private func errorString(_ archive: OpaquePointer?) -> String {
        guard let cstr = archive_error_string(archive) else { return AppSettings.shared.tr("error.unknown") }
        return String(cString: cstr)
    }

    private func decodePathname(of entry: OpaquePointer) -> String {
        if let utf8 = archive_entry_pathname_utf8(entry) {
            return String(cString: utf8)
        }
        if let raw = archive_entry_pathname(entry) {
            var bytes: [UInt8] = []
            var p = raw
            while p.pointee != 0 {
                bytes.append(UInt8(bitPattern: p.pointee))
                p = p.advanced(by: 1)
            }
            return PathDecoder.decode(bytes)
        }
        return ""
    }
}
