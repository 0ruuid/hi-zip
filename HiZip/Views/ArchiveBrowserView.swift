import SwiftUI

struct ArchiveBrowserView: View {
    let document: ArchiveDocument
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var state = state
        ArchiveOutline(
            items: document.items,
            selection: $state.selection,
            onOpen: { state.openFileInArchive($0) },
            onExtract: { state.extractWithPanel(paths: $0) },
            onSpace: {
                guard settings.quickLookWithSpace else { return }
                if QuickLookPanelController.shared.isVisible || state.previewURL != nil {
                    state.toggleQuickLookPanel()
                }
            },
            makePromise: { state.makeFilePromise(path: $0.path, isDirectory: $0.isDirectory) }
        )
        .id(settings.language)
        .navigationTitle(document.url.lastPathComponent)
        .onChange(of: state.selection) {
            state.updatePreview()
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: Binding(
                    get: { settings.showHiddenFiles },
                    set: { settings.showHiddenFiles = $0 }
                )) {
                    Image(systemName: settings.showHiddenFiles ? "eye" : "eye.slash")
                }
                .toggleStyle(.button)
                .help(settings.tr("settings.show_hidden"))
            }
            ToolbarItem(placement: .status) {
                Text(settings.tr("browser.file_count", Int64(document.fileCount), ByteCountFormatter.string(fromByteCount: document.totalSize, countStyle: .file)))
                    .foregroundStyle(.secondary)
            }
        }
    }
}
