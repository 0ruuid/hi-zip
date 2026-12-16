import Foundation
import UniformTypeIdentifiers

@Observable
final class AppSettings {
    static let shared = AppSettings()

    enum Appearance: String, CaseIterable {
        case system, light, dark

        var nameKey: String { "appearance.\(rawValue)" }
    }

    enum Language: String, CaseIterable, Identifiable {
        case system
        case zhHans = "zh-Hans"
        case zhHant = "zh-Hant"
        case en

        var id: String { rawValue }

        var bundle: Bundle {
            guard self != .system,
                  let path = Bundle.main.path(forResource: rawValue, ofType: "lproj"),
                  let bundle = Bundle(path: path) else { return .main }
            return bundle
        }
    }

    enum ArchiveFormatPreference: String, CaseIterable, Identifiable {
        case zip
        case sevenZip = "7z"
        case tarGz = "tar.gz"
        case tarBz2 = "tar.bz2"
        case tarXz = "tar.xz"
        case tar

        var id: String { rawValue }

        var utType: UTType {
            ArchiveFormat(rawValue: rawValue)?.utType ?? UTType.data
        }

        var supportsEncryption: Bool { self == .zip }

        var displayName: String { self == .zip ? "ZIP" : rawValue }

        static func matching(url: URL) -> ArchiveFormatPreference? {
            guard let format = ArchiveFormat.matching(url: url) else { return nil }
            return ArchiveFormatPreference(rawValue: format.rawValue)
        }
    }

    enum CompressionLevel: String, CaseIterable, Identifiable {
        case fastest
        case `default`
        case smallest

        var id: String { rawValue }

        var value: Int {
            switch self {
            case .fastest: return 1
            case .default: return 6
            case .smallest: return 9
            }
        }

        var nameKey: String { "level.\(rawValue)" }
    }

    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: Keys.appearance) } }
    var language: Language {
        didSet {
            defaults.set(language.rawValue, forKey: Keys.language)
        }
    }
    var showHiddenFiles: Bool { didSet { defaults.set(showHiddenFiles, forKey: Keys.showHiddenFiles) } }
    var revealAfterExtract: Bool { didSet { defaults.set(revealAfterExtract, forKey: Keys.revealAfterExtract) } }
    var keepArchiveJunk: Bool { didSet { defaults.set(keepArchiveJunk, forKey: Keys.keepArchiveJunk) } }
    var defaultFormat: ArchiveFormatPreference { didSet { defaults.set(defaultFormat.rawValue, forKey: Keys.defaultFormat) } }
    var compressionLevel: CompressionLevel { didSet { defaults.set(compressionLevel.rawValue, forKey: Keys.compressionLevel) } }
    var compressSkipTemp: Bool { didSet { defaults.set(compressSkipTemp, forKey: Keys.compressSkipTemp) } }
    var compressSkipVCS: Bool { didSet { defaults.set(compressSkipVCS, forKey: Keys.compressSkipVCS) } }
    var compressSkipHidden: Bool { didSet { defaults.set(compressSkipHidden, forKey: Keys.compressSkipHidden) } }
    var quickLookWithSpace: Bool { didSet { defaults.set(quickLookWithSpace, forKey: Keys.quickLookWithSpace) } }
    var showPreviewPane: Bool { didSet { defaults.set(showPreviewPane, forKey: Keys.showPreviewPane) } }
    var showTaskHUD: Bool { didSet { defaults.set(showTaskHUD, forKey: Keys.showTaskHUD) } }
    var wheelTrigger: ArchiveWheelTrigger {
        didSet { defaults.set(wheelTrigger.rawValue, forKey: Keys.wheelTrigger) }
    }

    var wheelShortcut: ArchiveWheelKey? {
        didSet { defaults.set(wheelShortcut.flatMap { try? JSONEncoder().encode($0) }, forKey: Keys.wheelShortcut) }
    }

    var hasWheelKeyboardTrigger: Bool { wheelTrigger != .off || wheelShortcut != nil }

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let appearance = "appAppearance"
        static let language = "appLanguage"
        static let showHiddenFiles = "showHiddenFiles"
        static let revealAfterExtract = "revealAfterExtract"
        static let keepArchiveJunk = "keepArchiveJunk"
        static let defaultFormat = "defaultArchiveFormat"
        static let compressionLevel = "defaultCompressionLevel"
        static let compressSkipTemp = "compressSkipTemp"
        static let compressSkipVCS = "compressSkipVCS"
        static let compressSkipHidden = "compressSkipHidden"
        static let quickLookWithSpace = "quickLookWithSpace"
        static let showPreviewPane = "showPreviewPane"
        static let showTaskHUD = "notifyOnCompletion" // Preserve the existing notification preference.
        static let wheelTrigger = "archiveWheelTrigger"
        static let wheelShortcut = "archiveWheelShortcut"
    }

    private init() {
        appearance = Appearance(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        language = Language(rawValue: defaults.string(forKey: Keys.language) ?? "") ?? .system
        showHiddenFiles = defaults.object(forKey: Keys.showHiddenFiles) as? Bool ?? true
        revealAfterExtract = defaults.object(forKey: Keys.revealAfterExtract) as? Bool ?? false
        keepArchiveJunk = defaults.object(forKey: Keys.keepArchiveJunk) as? Bool ?? false
        defaultFormat = ArchiveFormatPreference(rawValue: defaults.string(forKey: Keys.defaultFormat) ?? "") ?? .zip
        compressionLevel = CompressionLevel(rawValue: defaults.string(forKey: Keys.compressionLevel) ?? "") ?? .default
        compressSkipTemp = defaults.object(forKey: Keys.compressSkipTemp) as? Bool ?? true
        compressSkipVCS = defaults.object(forKey: Keys.compressSkipVCS) as? Bool ?? true
        compressSkipHidden = defaults.object(forKey: Keys.compressSkipHidden) as? Bool ?? false
        quickLookWithSpace = defaults.object(forKey: Keys.quickLookWithSpace) as? Bool ?? true
        showPreviewPane = defaults.object(forKey: Keys.showPreviewPane) as? Bool ?? true
        showTaskHUD = defaults.object(forKey: Keys.showTaskHUD) as? Bool ?? true
        wheelTrigger = ArchiveWheelTrigger(rawValue: defaults.string(forKey: Keys.wheelTrigger) ?? "") ?? .off
        wheelShortcut = defaults.data(forKey: Keys.wheelShortcut).flatMap { try? JSONDecoder().decode(ArchiveWheelKey.self, from: $0) }
    }

    var compressionFilter: CompressionFilter {
        CompressionFilter(skipTemp: compressSkipTemp, skipVCS: compressSkipVCS, skipHidden: compressSkipHidden)
    }

    func tr(_ key: String) -> String {
        language.bundle.localizedString(forKey: key, value: key, table: nil)
    }

    func tr(_ key: String, _ args: CVarArg...) -> String {
        String(format: tr(key), arguments: args)
    }
}
