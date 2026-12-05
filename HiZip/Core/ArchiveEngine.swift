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

    func listContents(of url: URL, password: String? = nil, includeHidden: Bool = true, editing: Bool = false) throws -> [ArchiveItem] {
        if ArchiveFormat.matching(url: url) == .rar {
            return try rarTool.listContents(of: url, password: password, includeHidden: includeHidden)
        }
        guard let archive = try openArchive(url, password: password, editing: editing) else { throw HiZipError.cannotCreate }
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

    // MARK: - Edit

    func editArchive(_ url: URL, revision: ArchiveRevision, edit: ArchiveEdit) throws -> (entries: [ArchiveItem], revision: ArchiveRevision) {
        guard let format = ArchiveFormat.matching(url: url), format.supportsEditing else { throw ArchiveEditError.readOnly }
        guard try ArchiveRevision(url) == revision else { throw ArchiveEditError.changed }
        let entries = try listContents(of: url, editing: true)
        guard !entries.contains(where: \.isEncrypted) else { throw ArchiveEditError.readOnly }
        let plan = try ArchiveEditPlan(edit: edit, entries: entries)
        guard !plan.isEmpty else {
            let current = try listContents(of: url)
            guard try ArchiveRevision(url) == revision else { throw ArchiveEditError.changed }
            return (current, revision)
        }

        let fm = FileManager.default
        let sourcePath = url.resolvingSymlinksInPath().path
        for addition in plan.additions {
            if ArchivePath.isSameOrDescendant(sourcePath, of: addition.url.resolvingSymlinksInPath().path) {
                throw ArchiveEditError.invalidDestination
            }
        }
        let mode = try fm.attributesOfItem(atPath: url.path)[.posixPermissions]
        let directory = url.deletingLastPathComponent().appendingPathComponent(".HiZip-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: directory) }
        let temporary = directory.appendingPathComponent(url.lastPathComponent)
        try rewriteArchive(url, to: temporary, format: format, plan: plan)
        let updated = try listContents(of: temporary)
        if let mode { try fm.setAttributes([.posixPermissions: mode], ofItemAtPath: temporary.path) }
        // Preserve Finder tags, quarantine and ACLs on the archive file itself.
        guard copyfile(url.path, temporary.path, nil, copyfile_flags_t(COPYFILE_XATTR | COPYFILE_ACL | COPYFILE_NOFOLLOW)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let updatedRevision = try ArchiveRevision(temporary)
        guard try ArchiveRevision(url) == revision else { throw ArchiveEditError.changed }
        // Both files are on the same volume. A failed rename leaves the original intact.
        guard rename(temporary.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return (updated, updatedRevision)
    }

    private func rewriteArchive(_ url: URL, to destination: URL, format: ArchiveFormat, plan: ArchiveEditPlan) throws {
        guard let reader = try openArchive(url, password: nil, editing: true) else { throw HiZipError.cannotCreate }
        defer { archive_read_free(reader) }
        guard let writer = archive_write_new() else { throw HiZipError.cannotCreate }
        defer { archive_write_free(writer) }

        var input: OpaquePointer?
        var status = archive_read_next_header(reader, &input)
        let family = archive_format(reader) & ARCHIVE_FORMAT_BASE_MASK
        let filter = archive_filter_code(reader, 0)
        let expected: (Int32, Int32)
        switch format {
        case .zip: expected = (ARCHIVE_FORMAT_ZIP, ARCHIVE_FILTER_NONE)
        case .sevenZip: expected = (ARCHIVE_FORMAT_7ZIP, ARCHIVE_FILTER_NONE)
        case .tar: expected = (ARCHIVE_FORMAT_TAR, ARCHIVE_FILTER_NONE)
        case .tarGz: expected = (ARCHIVE_FORMAT_TAR, ARCHIVE_FILTER_GZIP)
        case .tarBz2: expected = (ARCHIVE_FORMAT_TAR, ARCHIVE_FILTER_BZIP2)
        case .tarXz: expected = (ARCHIVE_FORMAT_TAR, ARCHIVE_FILTER_XZ)
        default: throw ArchiveEditError.readOnly
        }
        guard status == ARCHIVE_OK || status == ARCHIVE_EOF else { throw readFailure(reader, hasPassword: false) }
        guard family == expected.0, filter == expected.1,
              archive_filter_count(reader) == (filter == ARCHIVE_FILTER_NONE ? 1 : 2) else { throw ArchiveEditError.readOnly }
        switch format {
        case .zip:
            try requireWriteOK(archive_write_set_format_zip(writer), writer)
            try requireWriteOK(archive_write_set_format_option(writer, "zip", "hdrcharset", "UTF-8"), writer)
        case .sevenZip: try requireWriteOK(archive_write_set_format_7zip(writer), writer)
        default: try requireWriteOK(archive_write_set_format_pax_restricted(writer), writer)
        }
        try requireWriteOK(archive_write_add_filter(writer, filter), writer)
        try requireWriteOK(archive_write_open_filename(writer, destination.path), writer)

        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        while status != ARCHIVE_EOF {
            guard status == ARCHIVE_OK, let header = input else { throw readFailure(reader, hasPassword: false) }
            guard archive_entry_is_encrypted(header) == 0 else { throw ArchiveEditError.readOnly }
            let raw = decodePathname(of: header)
            if let path = ArchivePath.normalize(raw) {
                // Don't silently repair unsafe names in an archive the user only asked to edit.
                guard !raw.hasPrefix("/") else { throw ArchiveEditError.readOnly }
                if let output = plan.outputPath(for: path) {
                    guard let entry = archive_entry_clone(header) else { throw HiZipError.cannotCreate }
                    defer { archive_entry_free(entry) }
                    archive_entry_set_pathname_utf8(entry, output)
                    if let replacement = plan.replacement, replacement.path == path {
                        try writeReplacement(replacement, entry: entry, writer: writer)
                        status = archive_read_next_header(reader, &input)
                        continue
                    }
                    if let link = archive_entry_hardlink_utf8(entry) ?? archive_entry_hardlink(entry) {
                        guard family == ARCHIVE_FORMAT_TAR, let target = ArchivePath.normalize(String(cString: link)),
                              let newTarget = plan.outputPath(for: target) else { throw ArchiveEditError.invalidDestination }
                        archive_entry_set_hardlink(entry, newTarget)
                    }
                    try requireWriteOK(archive_write_header(writer, entry), writer)
                    while true {
                        let count = buffer.withUnsafeMutableBytes { archive_read_data(reader, $0.baseAddress, $0.count) }
                        if count == 0 { break }
                        guard count > 0 else { throw readFailure(reader, hasPassword: false) }
                        let size = buffer.withUnsafeBytes { archive_write_data(writer, $0.baseAddress, count) }
                        guard size == count else { throw HiZipError.readFailed(errorString(writer)) }
                    }
                    try requireWriteOK(archive_write_finish_entry(writer), writer)
                }
            } else if raw != "." && raw != "./" {
                throw ArchiveEditError.readOnly
            }
            status = archive_read_next_header(reader, &input)
        }
        for source in plan.additions {
            try writeAddition(writer, file: source.url, path: source.name)
        }
        if let folder = plan.newFolder {
            try writeEntry(writer: writer, file: nil, arcname: folder + "/", isDir: true, progress: nil)
            try requireWriteOK(archive_write_finish_entry(writer), writer)
        }
        try requireWriteOK(archive_write_close(writer), writer)
    }

    private func writeReplacement(_ replacement: ArchiveEditPlan.Replacement, entry: OpaquePointer, writer: OpaquePointer) throws {
        guard archive_entry_filetype(entry) == 0o100000, archive_entry_hardlink(entry) == nil,
              archive_entry_symlink(entry) == nil else { throw ArchiveEditError.invalidDestination }
        let url = replacement.url
        guard (try? ArchiveRevision(url, trackMetadata: true)) == replacement.revision else { throw ArchiveEditError.workingCopyChanged }
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { throw ArchiveEditError.workingCopyChanged }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw ArchiveEditError.workingCopyChanged }
        archive_entry_set_size(entry, info.st_size)
        archive_entry_set_mtime(entry, info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec)
        archive_entry_sparse_clear(entry)
        try requireWriteOK(archive_write_header(writer, entry), writer)
        var remaining = info.st_size
        while remaining > 0, let data = try handle.read(upToCount: Int(min(remaining, 1 << 20))), !data.isEmpty {
            let result = data.withUnsafeBytes { archive_write_data(writer, $0.baseAddress, $0.count) }
            guard result == data.count else { throw HiZipError.readFailed(errorString(writer)) }
            remaining -= Int64(data.count)
        }
        guard remaining == 0, (try? ArchiveRevision(url, trackMetadata: true)) == replacement.revision else { throw ArchiveEditError.workingCopyChanged }
        try requireWriteOK(archive_write_finish_entry(writer), writer)
    }

    @discardableResult
    private func writeAddition(_ writer: OpaquePointer?, file: URL, path: String, progress: Progress? = nil) throws -> Int {
        var info = stat()
        guard lstat(file.path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let kind = info.st_mode & S_IFMT
        guard kind == S_IFREG || kind == S_IFDIR || kind == S_IFLNK else { throw ArchiveEditError.invalidDestination }
        guard let entry = archive_entry_new() else { throw HiZipError.cannotCreate }
        defer { archive_entry_free(entry) }
        archive_entry_copy_stat(entry, &info)
        archive_entry_set_perm(entry, info.st_mode & 0o777)
        archive_entry_set_pathname_utf8(entry, path)
        if kind == S_IFLNK {
            archive_entry_set_symlink(entry, try FileManager.default.destinationOfSymbolicLink(atPath: file.path))
        }
        if kind != S_IFREG { archive_entry_set_size(entry, 0) }
        try requireWriteOK(archive_write_header(writer, entry), writer)
        if kind == S_IFREG {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            var remain = info.st_size
            while remain > 0, let data = try handle.read(upToCount: Int(min(remain, 1 << 20))), !data.isEmpty {
                let result = data.withUnsafeBytes { archive_write_data(writer, $0.baseAddress, $0.count) }
                guard result == data.count else { throw HiZipError.readFailed(errorString(writer)) }
                remain -= Int64(data.count)
                progress?.completedUnitCount += Int64(data.count)
            }
            guard remain == 0, try handle.read(upToCount: 1)?.isEmpty != false else { throw ArchiveEditError.changed }
        }
        try requireWriteOK(archive_write_finish_entry(writer), writer)
        var count = 1
        if kind == S_IFDIR {
            for child in try FileManager.default.contentsOfDirectory(at: file, includingPropertiesForKeys: nil) {
                count += try writeAddition(writer, file: child, path: path + "/" + child.lastPathComponent, progress: progress)
            }
        }
        return count
    }

    private func requireWriteOK(_ status: Int32, _ writer: OpaquePointer?) throws {
        guard status == ARCHIVE_OK else { throw HiZipError.readFailed(errorString(writer)) }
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
            let values = try resolved.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            if values.isDirectory == true, values.isPackage == true || ArchiveItem.packageType(for: resolved.lastPathComponent) != nil {
                return try writeAddition(writer, file: resolved, path: arcname, progress: progress)
            }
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
            if childIsDir, ArchiveItem.packageType(for: fileURL.lastPathComponent) != nil, !filter.skips(fileURL.lastPathComponent) {
                written += try writeAddition(writer, file: fileURL, path: arcname + "/" + relative, progress: progress)
                enumerator.skipDescendants()
                continue
            }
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

    private func openArchive(_ url: URL, password: String?, editing: Bool = false) throws -> OpaquePointer? {
        guard let archive = archive_read_new() else { return nil }
        archive_read_support_filter_all(archive)
        archive_read_support_format_all(archive)
        if editing {
            // Read AppleDouble as actual entries so ZIP rewrites can keep them.
            let status = archive_read_set_options(archive, "zip:!mac-ext,tar:!mac-ext,tar:read_concatenated_archives")
            if status != ARCHIVE_OK {
                let failure = HiZipError.readFailed(errorString(archive))
                archive_read_free(archive)
                throw failure
            }
        }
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
