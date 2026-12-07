import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings

    enum Category: String, CaseIterable, Identifiable {
        case general
        case extraction
        case browsing
        case compression
        case preview
        case notifications
        case archiveWheel

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .extraction: return "square.and.arrow.down"
            case .browsing: return "doc.text.magnifyingglass"
            case .compression: return "square.and.arrow.up"
            case .preview: return "eye"
            case .notifications: return "bell"
            case .archiveWheel: return "circle.dashed"
            }
        }

        var titleKey: String { "settings.\(rawValue)" }
    }

    @State private var selection: Category = .general

    var body: some View {
        HStack(spacing: 0) {
            List(Category.allCases, selection: $selection) { category in
                Label(settings.tr(category.titleKey), systemImage: category.icon)
                    .tag(category)
            }
            .listStyle(.sidebar)
            .frame(width: 180)

            Divider()

            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 600, height: 380)
    }

    @ViewBuilder
    private var detail: some View {
        @Bindable var settings = settings
        switch selection {
        case .general:
            Form {
                Section(settings.tr("settings.general")) {
                    Picker(settings.tr("settings.appearance"), selection: $settings.appearance) {
                        ForEach(AppSettings.Appearance.allCases, id: \.self) { appearance in
                            Text(settings.tr(appearance.nameKey)).tag(appearance)
                        }
                    }
                    Picker(selection: $settings.language) {
                        Text(settings.tr("settings.language_system")).tag(AppSettings.Language.system)
                        Text("简体中文").tag(AppSettings.Language.zhHans)
                        Text("繁體中文").tag(AppSettings.Language.zhHant)
                        Text("English").tag(AppSettings.Language.en)
                    } label: {
                        Text(settings.tr("settings.language"))
                    }
                }
            }
            .formStyle(.grouped)
        case .extraction:
            Form {
                Section(settings.tr("settings.extraction")) {
                    Toggle(settings.tr("settings.reveal_after_extract"), isOn: $settings.revealAfterExtract)
                    Toggle(settings.tr("settings.keep_junk"), isOn: $settings.keepArchiveJunk)
                }
            }
            .formStyle(.grouped)
        case .browsing:
            Form {
                Section(settings.tr("settings.browsing")) {
                    Toggle(settings.tr("settings.show_hidden"), isOn: $settings.showHiddenFiles)
                }
            }
            .formStyle(.grouped)
        case .compression:
            Form {
                Section(settings.tr("settings.compression")) {
                    Picker(selection: $settings.defaultFormat) {
                        ForEach(AppSettings.ArchiveFormatPreference.allCases) { format in
                            Text(format.displayName).tag(format)
                        }
                    } label: {
                        Text(settings.tr("settings.default_format"))
                    }
                    Picker(selection: $settings.compressionLevel) {
                        ForEach(AppSettings.CompressionLevel.allCases) { level in
                            Text(settings.tr(level.nameKey)).tag(level)
                        }
                    } label: {
                        Text(settings.tr("settings.compression_level"))
                    }
                    Toggle(settings.tr("settings.skip_temp"), isOn: $settings.compressSkipTemp)
                    Toggle(settings.tr("settings.skip_vcs"), isOn: $settings.compressSkipVCS)
                    Toggle(settings.tr("settings.skip_hidden"), isOn: $settings.compressSkipHidden)
                }
            }
            .formStyle(.grouped)
        case .preview:
            Form {
                Section(settings.tr("settings.preview")) {
                    Toggle(settings.tr("settings.quicklook_space"), isOn: $settings.quickLookWithSpace)
                    Toggle(settings.tr("settings.show_preview_pane"), isOn: $settings.showPreviewPane)
                }
            }
            .formStyle(.grouped)
        case .archiveWheel:
            ArchiveWheelSettings()
        case .notifications:
            Form {
                Section(settings.tr("settings.notifications")) {
                    Toggle(settings.tr("settings.notify_completion"), isOn: $settings.notifyOnCompletion)
                }
            }
            .formStyle(.grouped)
        }
    }
}
