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
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.tr("composer.title"))
                        .font(.headline)
                    Text(settings.tr("composer.save_to", composer.destination.deletingLastPathComponent().path(percentEncoded: false)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                Spacer()
                if composer.password != nil {
                    Label(settings.tr("archive.encrypted"), systemImage: "lock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.accentColor.opacity(0.1))

            Divider()

            ComposerOutline(
                items: composer.items,
                selection: $selection,
                expandRequest: expandRequest,
                onLoadChildren: { state.loadComposerChildren($0) },
                onMove: { ids, target in
                    for id in ids {
                        state.moveComposerNode(id, into: target)
                    }
                },
                onDropURLs: { urls, target in
                    state.addToComposer(urls, into: target)
                },
                onNewFolder: { state.composerNewFolder(into: $0) },
                onAddFiles: { addFiles(into: $0) },
                onRename: { id in
                    if let node = findNode(id, in: composer.items) {
                        rename(node)
                    }
                },
                onRemove: { state.removeComposerNode($0) }
            )
            .id(settings.language)
            .overlay {
                if composer.items.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.down.doc")
                            .font(.system(size: 44))
                            .foregroundStyle(.tertiary)
                        Text(settings.tr("composer.drop_hint"))
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Text(settings.tr("composer.drop_hint2"))
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                }
            }

            Divider()

            HStack {
                Button(settings.tr("composer.new_folder")) {
                    expandRequest = .init(target: selectedFolder)
                    state.composerNewFolder(into: selectedFolder)
                }
                Button(settings.tr("composer.add_files")) {
                    expandRequest = .init(target: selectedFolder)
                    addFiles(into: selectedFolder)
                }
                Button {
                    showPasswordField.toggle()
                    if !showPasswordField {
                        state.setComposerPassword(nil)
                    }
                } label: {
                    Image(systemName: composer.password != nil ? "lock.fill" : "lock")
                }
                .help(settings.tr("composer.password_help"))
                .disabled(!currentFormat.supportsEncryption)
                if showPasswordField && currentFormat.supportsEncryption {
                    SecureField(settings.tr("composer.password_placeholder"), text: Binding(
                        get: { composer.password ?? "" },
                        set: { state.setComposerPassword($0) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                }
                Spacer()
                Text(selectedFolder != nil ? settings.tr("composer.add_to_selected") : settings.tr("composer.item_count", Int64(composer.items.count)))
                    .foregroundStyle(.secondary)
                Menu(currentFormat.displayName) {
                    ForEach(AppSettings.ArchiveFormatPreference.allCases) { format in
                        Button {
                            state.setComposerFormat(format)
                        } label: {
                            if format == currentFormat {
                                SwiftUI.Label(format.displayName, systemImage: "checkmark")
                            } else {
                                Text(format.displayName)
                            }
                        }
                    }
                }
                .menuStyle(.borderlessButton)
                .frame(width: 90)
                Button(settings.tr("composer.compress")) {
                    state.compressComposer()
                }
                .buttonStyle(.borderedProminent)
                .disabled(composer.items.isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(10)
        }
        .navigationTitle(composer.destination.lastPathComponent)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(settings.tr("common.cancel")) {
                    state.cancelComposer()
                }
            }
        }
        .onChange(of: selection) {
            updatePreviewFromSelection()
        }
        .onChange(of: composer.items) {
            updatePreviewFromSelection()
        }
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
        let alert = NSAlert()
        alert.messageText = settings.tr("menu.rename")
        alert.addButton(withTitle: settings.tr("common.ok"))
        alert.addButton(withTitle: settings.tr("common.cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = node.name
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        state.renameComposerNode(node.id, to: name)
    }

    private func addFiles(into folderID: UUID?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        state.addToComposer(panel.urls, into: folderID)
    }
}
