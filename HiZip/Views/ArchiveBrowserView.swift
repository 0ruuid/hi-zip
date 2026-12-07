import SwiftUI

struct ArchiveBrowserView: View {
    let document: ArchiveDocument
    let showPreview: Bool
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var state = state
        WorkspacePanes(showPreview: showPreview) {
            VStack(spacing: 0) {
                ArchiveOutline(
                    items: document.items,
                    selection: $state.selection,
                    onOpen: { state.openFileInArchive($0) },
                    onExtract: { state.extractWithPanel(paths: $0) },
                    onSpace: state.previewWithSpace,
                    onNewFolder: { state.newArchiveFolder(into: $0) },
                    editable: document.isEditable && !state.isEditingArchive,
                    onEdit: { state.editArchive($0) },
                    onRename: { path in ArchiveEditPanels.rename(path) { state.editArchive(.rename(path, to: $0)) } },
                    onDelete: { paths in
                        ArchiveEditPanels.remove(paths, from: document.url.lastPathComponent) { state.editArchive(.delete(paths)) }
                    },
                    makePromise: { state.makeFilePromise(item: $0) }
                )
                .disabled(state.isEditingArchive)
                .id(settings.language)
                .onChange(of: state.selection) { state.updatePreview() }

                Divider()
                HStack {
                    Text(settings.tr("browser.file_count", Int64(document.fileCount), ByteCountFormatter.string(fromByteCount: document.totalSize, countStyle: .file)))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    if state.isEditingArchive {
                        ProgressView().controlSize(.small)
                        Text(settings.tr("edit.saving")).fixedSize()
                    } else if !document.isEditable {
                        Text(settings.tr("edit.read_only_label")).fixedSize().help(settings.tr("edit.read_only"))
                    }
                    if !state.selection.isEmpty {
                        Text(settings.tr("browser.selected_count", Int64(state.selection.count))).fixedSize()
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .frame(height: 28)
            }
        } preview: {
            PreviewPane(title: state.selection.count == 1 ? state.selection.first : nil, showsSpaceHint: true)
        }
    }
}
