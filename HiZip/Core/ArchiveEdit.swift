import Foundation
import Darwin

struct ArchiveRevision: Equatable {
    private let device: dev_t
    private let inode: ino_t
    private let size: off_t
    private let modified: timespec
    private let changed: timespec?

    init(_ url: URL, trackMetadata: Bool = false) throws {
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard info.st_mode & S_IFMT == S_IFREG else { throw ArchiveEditError.readOnly }
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        modified = info.st_mtimespec
        changed = trackMetadata ? info.st_ctimespec : nil
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.device == rhs.device && lhs.inode == rhs.inode && lhs.size == rhs.size
            && lhs.modified.tv_sec == rhs.modified.tv_sec && lhs.modified.tv_nsec == rhs.modified.tv_nsec
            && lhs.changed?.tv_sec == rhs.changed?.tv_sec && lhs.changed?.tv_nsec == rhs.changed?.tv_nsec
    }
}

enum ArchiveEdit {
    case add([URL], into: String?)
    case newFolder(String)
    case move([String], into: String?)
    case rename(String, to: String)
    case delete([String])
    case replaceContents(String, with: URL, revision: ArchiveRevision)
}

enum ArchiveEditError: LocalizedError {
    case readOnly, changed, workingCopyChanged, invalidDestination, invalidName, conflict(String)

    var errorDescription: String? {
        let settings = AppSettings.shared
        switch self {
        case .readOnly: return settings.tr("edit.read_only")
        case .changed: return settings.tr("edit.changed")
        case .workingCopyChanged: return settings.tr("edit.working_copy_changed")
        case .invalidDestination: return settings.tr("edit.invalid_destination")
        case .invalidName: return settings.tr("edit.invalid_name")
        case .conflict(let path): return settings.tr("edit.conflict", path)
        }
    }
}

struct ArchiveEditPlan {
    private var changes: [String: String] = [:]
    private var removed: [String] = []
    private var sidecars: [String: String] = [:]

    struct Addition {
        let name: String
        let url: URL
    }

    struct Replacement {
        let path: String
        let url: URL
        let revision: ArchiveRevision
    }

    private(set) var additions: [Addition] = []
    private(set) var replacement: Replacement?
    private(set) var newFolder: String?

    init(edit: ArchiveEdit, entries: [ArchiveItem]) throws {
        var paths: [String: Bool] = [:]
        for entry in entries {
            guard paths.updateValue(entry.isDirectory, forKey: entry.path) == nil else {
                throw ArchiveEditError.conflict(entry.path)
            }
        }
        for entry in entries {
            var path = Self.parent(of: entry.path)
            while !path.isEmpty, paths[path] == nil {
                paths[path] = true
                path = Self.parent(of: path)
            }
            guard path.isEmpty || paths[path] == true else { throw ArchiveEditError.conflict(path) }
        }

        func checkDestination(_ path: String?) throws {
            guard let path else { return }
            guard paths[path] == true,
                  !path.split(separator: "/").contains(where: { ArchiveItem.packageType(for: String($0)) != nil }) else {
                throw ArchiveEditError.invalidDestination
            }
        }
        func selected(_ selection: [String]) throws -> [String] {
            guard selection.allSatisfy({ paths[$0] != nil }) else { throw ArchiveEditError.invalidDestination }
            return ArchivePath.normalizedSelection(selection, skipJunkFiles: false) ?? []
        }

        switch edit {
        case .add(let urls, let target):
            try checkDestination(target)
            let prefix = target.map { $0 + "/" } ?? ""
            additions = try urls.map { url in
                guard url.isFileURL else { throw ArchiveEditError.invalidDestination }
                return Addition(name: prefix + (try Self.validName(url.lastPathComponent)), url: url)
            }
        case .newFolder(let path):
            let parent = ArchivePath.parent(of: path)
            try checkDestination(parent)
            _ = try Self.validName(Self.name(of: path))
            guard ArchivePath.normalize(path) == path else { throw ArchiveEditError.invalidName }
            newFolder = path
        case .move(let selection, let target):
            try checkDestination(target)
            let prefix = target.map { $0 + "/" } ?? ""
            for path in try selected(selection) {
                if let target, ArchivePath.isSameOrDescendant(target, of: path) { throw ArchiveEditError.invalidDestination }
                let destination = prefix + Self.name(of: path)
                if destination != path { changes[path] = destination }
            }
        case .rename(let path, let name):
            _ = try selected([path])
            let parent = Self.parent(of: path)
            let destination = (parent.isEmpty ? "" : parent + "/") + (try Self.validName(name))
            if destination != path { changes[path] = destination }
        case .delete(let selection):
            removed = try selected(selection)
        case .replaceContents(let path, let url, let revision):
            guard paths[path] == false, url.isFileURL else { throw ArchiveEditError.invalidDestination }
            replacement = Replacement(path: path, url: url, revision: revision)
        }

        for path in paths.keys where path.hasPrefix("__MACOSX/") && Self.name(of: path).hasPrefix("._") {
            let member = Self.parent(of: String(path.dropFirst("__MACOSX/".count)))
            let name = Self.name(of: path).dropFirst(2)
            let original = member.isEmpty ? String(name) : member + "/" + name
            guard paths[original] != nil else { continue }
            if let target = outputPath(for: original) {
                guard target != original else { continue }
                let folder = Self.parent(of: target)
                sidecars[path] = "__MACOSX/" + (folder.isEmpty ? "" : folder + "/") + "._" + Self.name(of: target)
            } else {
                removed.append(path)
            }
        }

        // Include implied directories and hidden entries in collision checks.
        var unaffected: Set<String> = []
        var destinations: Set<String> = []
        for path in paths.keys {
            if let new = outputPath(for: path), new == path { unaffected.insert(Self.collisionKey(path)) }
        }
        for destination in Array(changes.values) + Array(sidecars.values) + additions.map(\.name) + [newFolder].compactMap({ $0 }) {
            let key = Self.collisionKey(destination)
            guard !unaffected.contains(key), destinations.insert(key).inserted else { throw ArchiveEditError.conflict(destination) }
        }
    }

    var isEmpty: Bool { changes.isEmpty && removed.isEmpty && additions.isEmpty && replacement == nil && newFolder == nil }

    func outputPath(for path: String) -> String? {
        if removed.contains(where: { ArchivePath.isSameOrDescendant(path, of: $0) }) { return nil }
        if let sidecar = sidecars[path] { return sidecar }
        if let (source, target) = changes.first(where: { ArchivePath.isSameOrDescendant(path, of: $0.key) }) {
            return target + path.dropFirst(source.count)
        }
        return path
    }

    static func parent(of path: String) -> String {
        path.lastIndex(of: "/").map { String(path[..<$0]) } ?? ""
    }

    static func name(of path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    static func collisionKey(_ path: String) -> String {
        path.precomposedStringWithCanonicalMapping.folding(options: .caseInsensitive, locale: nil)
    }

    static func validName(_ name: String) throws -> String {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"), !name.utf8.contains(0) else {
            throw ArchiveEditError.invalidName
        }
        return name
    }
}
