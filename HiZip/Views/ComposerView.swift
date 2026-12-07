import SwiftUI
import AppKit

struct ComposerView: View {
    let composer: ComposerState
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings
    @State private var selection = Set<UUID>()
    @State private var expandRequest: ComposerOutline.ExpandRequest?
    @State private var showPasswordField = false

    private var selectedFolder: UUID? {
        guard selection.count == 1, let id = selection.first,
              let node = findNode(id, in: composer.items), node.acceptsChildren else { return nil }
        return id
    }

    private var currentFormat: AppSettings.ArchiveFormatPreference {
        AppSettings.ArchiveFormatPreference.matching(url: composer.destination) ?? .zip
    }

    private func findNode(_ id: UUID, in nodes: [ComposerNode]) -> ComposerNode? {
        for node in nodes {
            if node.id == id { return node }
            if let found = findNode(id, in: node.children ?? []) { return found }
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "shippingbox")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.tr("composer.title"))
                        .font(.headline)
                    let destination = settings.tr("composer.save_to", composer.destination.deletingLastPathComponent().path(percentEncoded: false))
                    Text(destination)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(destination)
                }
                Spacer(minLength: 0)
                if composer.password != nil {
                    Label(settings.tr("archive.encrypted"), systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)


            Divider()

            ComposerOutline(
                items: composer.items,
                selection: $selection,
                expandRequest: expandRequest,
                onLoadChildren: { state.loadComposerChildren($0) },
                onMove: { ids, target in
                    expandRequest = .init(target: target)
                    for id in ids {
                        state.moveComposerNode(id, into: target)
                    }
                },
                onDropURLs: { urls, target in
                    expandRequest = .init(target: target)
                    state.addToComposer(urls, into: target)
                },
                onNewFolder: { newFolder(into: $0) },
                onAddFiles: { folder in
                    expandRequest = .init(target: folder)
                    addFiles(into: folder)
                },
                onSpace: state.previewWithSpace,
                onRename: { id in
                    if let node = findNode(id, in: composer.items) {
                        rename(node)
                    }
                },
                onRemove: { state.removeComposerNode($0) },
                makePromise: { id in
                    guard let node = findNode(id, in: composer.items) else { return nil }
                    return state.makeComposerFilePromise(node: node)
                }
            )
            .id(settings.language)
            .overlay {
                if composer.items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.down.doc")
                            .font(.system(size: 36, weight: .light))
                            .frame(width: 68, height: 68)
                            .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 16))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(settings.tr("composer.drop_hint"))
                            .font(.headline)
                        Text(settings.tr("composer.drop_hint2"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                }
            }

            Divider()

            ViewThatFits(in: .horizontal) {
                controlBar(compact: false)
                controlBar(compact: true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            if showPasswordField && currentFormat.supportsEncryption {
                Divider()
                SecureField(settings.tr("composer.password_placeholder"), text: Binding(
                    get: { composer.password ?? "" },
                    set: { state.setComposerPassword($0) }
                ))
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 260)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
        .onChange(of: selection) {
            updatePreviewFromSelection()
        }
        .onChange(of: composer.items) {
            updatePreviewFromSelection()
        }
    }

    private func controlBar(compact: Bool) -> some View {
        HStack(spacing: 8) {
            itemActions(compact: compact)
            Spacer(minLength: 4)
            if !compact {
                Text(selectedFolder != nil ? settings.tr("composer.add_to_selected") : settings.tr("composer.item_count", Int64(composer.items.count)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            compressionActions
        }
    }

    private func itemActions(compact: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                newFolder(into: selectedFolder)
            } label: {
                itemLabel(settings.tr("composer.new_folder"), icon: "folder.badge.plus", compact: compact)
            }
            .help(settings.tr("composer.new_folder"))
            .buttonStyle(ArchiveChromeButtonStyle(iconOnly: compact))

            Button {
                expandRequest = .init(target: selectedFolder)
                addFiles(into: selectedFolder)
            } label: {
                itemLabel(settings.tr("composer.add_files"), icon: "plus", compact: compact)
            }
            .help(settings.tr("composer.add_files"))
            .buttonStyle(ArchiveChromeButtonStyle(iconOnly: compact))
        }
        .fixedSize()
    }

    @ViewBuilder private func itemLabel(_ title: String, icon: String, compact: Bool) -> some View {
        if compact {
            Label(title, systemImage: icon).labelStyle(.iconOnly)
        } else {
            Text(title)
        }
    }

    private var compressionActions: some View {
        HStack(spacing: 6) {
            Button {
                showPasswordField.toggle()
                if !showPasswordField { state.setComposerPassword(nil) }
            } label: {
                Image(systemName: composer.password != nil ? "lock.fill" : "lock")
            }
            .buttonStyle(ArchiveChromeButtonStyle(iconOnly: true, emphasized: showPasswordField && currentFormat.supportsEncryption))
            .accessibilityLabel(settings.tr("composer.password_help"))
            .help(settings.tr("composer.password_help"))
            .disabled(!currentFormat.supportsEncryption)

            Menu {
                ForEach(AppSettings.ArchiveFormatPreference.allCases) { format in
                    Button {
                        state.setComposerFormat(format)
                    } label: {
                        if format == currentFormat {
                            Label(format.displayName, systemImage: "checkmark")
                        } else {
                            Text(format.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(currentFormat.displayName)
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
                .font(.system(size: 12))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(.primary.opacity(0.065), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel(settings.tr("composer.format"))
            .accessibilityValue(currentFormat.displayName)

            Button(settings.tr("composer.compress"), action: state.compressComposer)
                .buttonStyle(ArchiveChromeButtonStyle(emphasized: true))
                .disabled(composer.items.isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
        }
        .fixedSize()
    }

    private func updatePreviewFromSelection() {
        if selection.count == 1, let id = selection.first,
           let node = findNode(id, in: composer.items), let url = node.source {
            state.previewURL = url
        } else {
            state.previewURL = nil
        }
        QuickLookPanelController.shared.update(url: state.previewURL)
    }

    private func rename(_ node: ComposerNode) {
        ArchiveEditPanels.rename(node.name) { state.renameComposerNode(node.id, to: $0) }
    }

    private func newFolder(into folder: UUID?) {
        if state.composerNewFolder(into: folder) { expandRequest = .init(target: folder) }
    }

    private func addFiles(into folderID: UUID?) {
        ArchiveEditPanels.add { state.addToComposer($0, into: folderID) }
    }
}
