import AppKit

enum FolderAccess {
    /// 非沙盒构建：直接返回目标目录，无需授权或书签。
    @MainActor
    static func requestWriteAccess(to directory: URL) -> URL? {
        directory
    }
}
