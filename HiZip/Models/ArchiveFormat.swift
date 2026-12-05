import UniformTypeIdentifiers

enum ArchiveFormat: String, CaseIterable {
    case zip
    case sevenZip = "7z"
    case tarGz = "tar.gz"
    case tarBz2 = "tar.bz2"
    case tarXz = "tar.xz"
    case tar
    case gzip = "gz"
    case bzip2 = "bz2"
    case xz
    case rar

    var supportsEditing: Bool {
        switch self {
        case .zip, .sevenZip, .tar, .tarGz, .tarBz2, .tarXz: return true
        case .gzip, .bzip2, .xz, .rar: return false
        }
    }

    var typeIdentifier: String {
        switch self {
        case .zip: return "com.pkware.zip-archive"
        case .sevenZip: return "org.7-zip.7-zip-archive"
        case .tarGz: return "org.gnu.gnu-zip-tar-archive"
        case .tarBz2: return "public.tar-bzip2-archive"
        case .tarXz: return "org.tukaani.xz-tar-archive"
        case .tar: return "public.tar-archive"
        case .gzip: return "org.gnu.gnu-zip-archive"
        case .bzip2: return "org.bzip.bzip2-archive"
        case .xz: return "org.tukaani.xz-archive"
        case .rar: return "com.rarlab.rar-archive"
        }
    }

    var utType: UTType { UTType(importedAs: typeIdentifier) }

    var fileExtensions: [String] {
        switch self {
        case .tarGz: return ["tar.gz", "tgz"]
        case .tarBz2: return ["tar.bz2", "tbz2"]
        case .tarXz: return ["tar.xz", "txz"]
        default: return [rawValue]
        }
    }

    static let allTypes: [UTType] = allCases.map(\.utType)

    static func matching(url: URL) -> ArchiveFormat? {
        let name = url.lastPathComponent.lowercased()
        return allCases
            .sorted { $0.fileExtensions.joined().count > $1.fileExtensions.joined().count }
            .first { format in format.fileExtensions.contains { name.hasSuffix("." + $0) } }
    }
}
