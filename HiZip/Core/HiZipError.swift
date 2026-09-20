import Foundation

enum HiZipError: LocalizedError, Equatable {
    case cannotCreate
    case openFailed(String)
    case readFailed(String)
    case passwordRequired
    case passwordIncorrect
    case cancelled

    var category: String {
        switch self {
        case .cannotCreate: return "cannot-create"
        case .openFailed: return "open-failed"
        case .readFailed: return "read-failed"
        case .passwordRequired: return "password-required"
        case .passwordIncorrect: return "password-incorrect"
        case .cancelled: return "cancelled"
        }
    }

    var errorDescription: String? {
        switch self {
        case .cannotCreate: return AppSettings.shared.tr("error.engine_create")
        case .openFailed(let message): return AppSettings.shared.tr("error.open_failed", message)
        case .readFailed(let message): return AppSettings.shared.tr("error.read_failed", message)
        case .passwordRequired: return AppSettings.shared.tr("error.password_required")
        case .passwordIncorrect: return AppSettings.shared.tr("error.password_incorrect")
        case .cancelled: return AppSettings.shared.tr("error.cancelled")
        }
    }
}
