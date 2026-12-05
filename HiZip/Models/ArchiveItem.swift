import Foundation
import AppKit
import UniformTypeIdentifiers

struct ArchiveItem: Identifiable, Hashable {
    let path: String
    let name: String
    var size: Int64
    let mtime: Date?
    let isDirectory: Bool
    let isEncrypted: Bool
    var children: [ArchiveItem]?

    var id: String { path }
    let packageType: UTType?
    var isFolder: Bool { isDirectory && packageType == nil }

    static func packageType(for name: String) -> UTType? {
        let ext = (name as NSString).pathExtension.lowercased()
        if ext == "app" { return .applicationBundle }
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext),
              type.conforms(to: .package) || type.conforms(to: .bundle) else { return nil }
        return type
    }

    init(path: String, size: Int64, mtime: Date?, isDirectory: Bool, isEncrypted: Bool = false, children: [ArchiveItem]? = nil) {
        self.path = path
        self.size = size
        self.mtime = mtime
        self.isDirectory = isDirectory
        self.isEncrypted = isEncrypted
        self.children = children
        let name = path.split(separator: "/").last.map(String.init) ?? path
        self.name = name
        packageType = isDirectory ? Self.packageType(for: name) : nil
    }

    static func buildTree(from entries: [ArchiveItem]) -> [ArchiveItem] {
        func parentPath(of path: String) -> String {
            guard let idx = path.lastIndex(of: "/") else { return "" }
            return String(path[..<idx])
        }

        var nodes: [String: ArchiveItem] = [:]
        for entry in entries {
            nodes[entry.path] = entry
        }
        for entry in entries {
            var p = parentPath(of: entry.path)
            while !p.isEmpty {
                if nodes[p] == nil {
                    nodes[p] = ArchiveItem(path: p, size: 0, mtime: nil, isDirectory: true)
                }
                p = parentPath(of: p)
            }
        }

        var childrenOf: [String: [String]] = [:]
        var roots: [String] = []
        for path in nodes.keys {
            let parent = parentPath(of: path)
            if parent.isEmpty {
                roots.append(path)
            } else {
                childrenOf[parent, default: []].append(path)
            }
        }

        func sortPaths(_ paths: [String]) -> [String] {
            paths.sorted { lhs, rhs in
                let l = nodes[lhs]!, r = nodes[rhs]!
                if l.isFolder != r.isFolder { return l.isFolder }
                return l.name.localizedStandardCompare(r.name) == .orderedAscending
            }
        }

        func assemble(_ path: String) -> ArchiveItem {
            var node = nodes[path]!
            if let childPaths = childrenOf[path] {
                let children = sortPaths(childPaths).map(assemble)
                node.children = node.isFolder ? children : nil
                node.size = children.reduce(0) { $0 + $1.size }
            }
            return node
        }

        return sortPaths(roots).map(assemble)
    }
}

extension ArchiveItem {
    var icon: NSImage {
        if let packageType { return NSWorkspace.shared.icon(for: packageType) }
        if isDirectory {
            return NSWorkspace.shared.icon(for: .folder)
        }
        let ext = (name as NSString).pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
            return NSWorkspace.shared.icon(for: type)
        }
        return NSWorkspace.shared.icon(for: .data)
    }

    var formattedSize: String {
        isFolder ? "—" : ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}
