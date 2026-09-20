import os.log

enum HiZipLogger {
    static let subsystem = "com.hiusers.hizip.app"
    static let archive = Logger(subsystem: subsystem, category: "Archive")
    static let quickAction = Logger(subsystem: subsystem, category: "QuickAction")
    static let app = Logger(subsystem: subsystem, category: "App")

    static func failure(_ error: Error, operation: String) {
        let category = (error as? HiZipError)?.category ?? "unknown"
        archive.error("operation=\(operation, privacy: .public) category=\(category, privacy: .public) details=\(error.localizedDescription, privacy: .private)")
    }
}
