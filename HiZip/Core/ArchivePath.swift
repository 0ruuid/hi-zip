import Foundation

enum ArchivePath {
    static func normalize(_ path: String) -> String? {
        guard !path.isEmpty, !path.utf8.contains(0) else { return nil }
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        let normalized = components.filter { $0 != "." }
        guard !normalized.isEmpty, !normalized.contains(where: { $0 == ".." }) else { return nil }
        return normalized.map(String.init).joined(separator: "/")
    }

    static func isJunk(_ path: String) -> Bool {
        path == "__MACOSX"
            || path.hasPrefix("__MACOSX/")
            || path == ".DS_Store"
            || path.hasSuffix("/.DS_Store")
    }

    static func normalizedSelection(_ paths: [String]?, skipJunkFiles: Bool = true) -> [String]? {
        guard let paths else { return nil }
        var result: [String] = []
        for path in paths.compactMap(normalize).sorted(by: { $0.count < $1.count }) {
            guard !path.isEmpty, !skipJunkFiles || !isJunk(path) else { continue }
            guard !result.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) else { continue }
            result.append(path)
        }
        return result
    }

    static func isSameOrDescendant(_ path: String, of root: String) -> Bool {
        path == root || path.hasPrefix(root + "/")
    }

    static func relativeOutputPath(for path: String, selectedPaths: [String]?, flattenSelectedPaths: Bool) -> String {
        guard flattenSelectedPaths, let selectedPaths,
              let selectedPath = selectedPaths.first(where: { isSameOrDescendant(path, of: $0) }),
              let name = selectedPath.split(separator: "/").last else {
            return path
        }
        let suffix = path == selectedPath ? "" : String(path.dropFirst(selectedPath.count + 1))
        return String(name) + (suffix.isEmpty ? "" : "/" + suffix)
    }

    static func parent(of path: String) -> String? {
        path.lastIndex(of: "/").map { String(path[..<$0]) }
    }

    static func topLevelComponent(of path: String) -> String? {
        path.split(separator: "/", omittingEmptySubsequences: true).first.map(String.init)
    }
}
