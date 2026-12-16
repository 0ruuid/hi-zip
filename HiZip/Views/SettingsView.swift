import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var selection: Category = .general

    enum Category: String, CaseIterable {
        case general, files, compression, archiveWheel

        var icon: String {
            switch self {
            case .general: "switch.2"
            case .files: "folder"
            case .compression: "archivebox"
            case .archiveWheel: "circle.hexagongrid"
            }
        }

        var titleKey: String { "settings.\(rawValue)" }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(Category.allCases, id: \.self) { category in
                    Button { selection = category } label: {
                        VStack(spacing: 4) {
                            Image(systemName: category.icon)
                                .font(.system(size: 19, weight: .medium))
                                .frame(height: 22)
                            Text(settings.tr(category.titleKey))
                                .font(.callout.weight(.medium))
                        }
                        .frame(minWidth: 68)
                        .padding(.horizontal, 10)
                        .frame(height: 54)
                    }
                    .buttonStyle(SettingsTabStyle(selected: selection == category))
                    .focusEffectDisabled(selection == category)
                    .accessibilityAddTraits(selection == category ? .isSelected : [])
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 12)
            Divider()
            VStack(spacing: 20) {
                switch selection {
                case .general: general
                case .files: files
                case .compression: compression
                case .archiveWheel: ArchiveWheelSettings()
                }
            }
            .toggleStyle(.switch)
            .padding(.horizontal, 40)
            .padding(.top, 22)
            .padding(.bottom, 30)
        }
        .frame(width: 652)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(settings.tr(selection.titleKey))
    }

    private func toggle(_ key: String, _ value: Binding<Bool>) -> some View {
        SettingsRow {
            Toggle(isOn: value) {
                Text(settings.tr(key))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
    }

    @ViewBuilder private var general: some View {
        @Bindable var settings = settings
        SettingsGroup(title: settings.tr("settings.appearance")) {
            HStack(spacing: 24) {
                ForEach(AppSettings.Appearance.allCases, id: \.self) { choice in
                    let selected = choice == settings.appearance
                    Button { settings.appearance = choice } label: {
                        VStack(spacing: 9) {
                            AppearancePreview(choice: choice)
                                .padding(4)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5)
                                }
                            Text(settings.tr(choice.nameKey))
                                .fontWeight(selected ? .semibold : .regular)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 13)
        }
        SettingsGroup {
            SettingsRow(title: settings.tr("settings.language")) {
                Picker(settings.tr("settings.language"), selection: $settings.language) {
                    Text(settings.tr("settings.language_system")).tag(AppSettings.Language.system)
                    Text("简体中文").tag(AppSettings.Language.zhHans)
                    Text("繁體中文").tag(AppSettings.Language.zhHant)
                    Text("English").tag(AppSettings.Language.en)
                }
                .labelsHidden()
                .frame(width: 150)
            }
            Divider()
            toggle("settings.task_hud", $settings.showTaskHUD)
        }
    }

    @ViewBuilder private var files: some View {
        @Bindable var settings = settings
        SettingsGroup(title: settings.tr("settings.browsing")) {
            toggle("settings.show_hidden", $settings.showHiddenFiles)
            Divider()
            toggle("settings.show_preview_pane", $settings.showPreviewPane)
            Divider()
            toggle("settings.quicklook_space", $settings.quickLookWithSpace)
        }
        SettingsGroup(title: settings.tr("settings.extraction")) {
            toggle("settings.reveal_after_extract", $settings.revealAfterExtract)
            Divider()
            toggle("settings.keep_junk", $settings.keepArchiveJunk)
        }
    }

    @ViewBuilder private var compression: some View {
        @Bindable var settings = settings
        SettingsGroup(title: settings.tr("settings.compression")) {
            SettingsRow(title: settings.tr("settings.default_format")) {
                Picker(settings.tr("settings.default_format"), selection: $settings.defaultFormat) {
                    ForEach(AppSettings.ArchiveFormatPreference.allCases) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
            }
            Divider()
            SettingsRow(title: settings.tr("settings.compression_level")) {
                Picker(settings.tr("settings.compression_level"), selection: $settings.compressionLevel) {
                    ForEach(AppSettings.CompressionLevel.allCases) { level in
                        Text(settings.tr(level.nameKey)).tag(level)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 306)
            }
        }
        SettingsGroup(title: settings.tr("settings.exclusions")) {
            toggle("settings.skip_temp", $settings.compressSkipTemp)
                .help(".DS_Store, __MACOSX, Thumbs.db")
            Divider()
            toggle("settings.skip_vcs", $settings.compressSkipVCS)
            Divider()
            toggle("settings.skip_hidden", $settings.compressSkipHidden)
        }
    }
}

private struct SettingsTabStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .foregroundStyle(selected ? Color.accentColor : .secondary)
            .background {
                if selected {
                    shape.fill(scheme == .dark ? Color(white: 0.26) : .white)
                        .shadow(color: .black.opacity(0.11), radius: 7, y: 2)
                }
                shape.fill(.primary.opacity(configuration.isPressed ? 0.10 : hovered && !selected ? 0.055 : 0))
            }
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}

struct SettingsGroup<Content: View>: View {
    var title: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: .leading, spacing: 7) {
            if let title {
                Text(title)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 10)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(spacing: 0, content: content)
                .padding(.horizontal, 15)
                .frame(maxWidth: .infinity)
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.72), in: shape)
                .overlay { shape.strokeBorder(.primary.opacity(0.09)) }
        }
    }
}

struct SettingsRow<Content: View>: View {
    var title: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 10) {
            if let title {
                Text(title)
                Spacer(minLength: 4)
            }
            content()
        }
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
    }
}
