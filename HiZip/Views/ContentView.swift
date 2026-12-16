import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var state = state
        return roundedLayout
        .background(ArchiveWindowChrome())
        .fileImporter(
            isPresented: $state.showImporter,
            allowedContentTypes: ArchiveFormat.allTypes,
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                state.open(url: url)
            }
        }
        .onOpenURL { url in
            if url.scheme == "hizip" {
                state.handleActionURL(url)
            } else {
                state.open(url: url)
            }
        }
        .onChange(of: settings.showHiddenFiles) {
            state.refreshDocument()
        }
        .alert(
            settings.tr("edit.failed"),
            isPresented: Binding(get: { state.archiveEditError != nil }, set: { if !$0 { state.archiveEditError = nil; state.retainedEditURL = nil } })
        ) {
            if let file = state.retainedEditURL {
                Button(settings.tr("edit.reveal_copy")) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            }
            Button(settings.tr("common.ok"), role: .cancel) {}
        } message: {
            Text(state.archiveEditError ?? "")
        }
        .alert(
            settings.tr("error.open_archive_title"),
            isPresented: Binding(
                get: { state.errorMessage != nil },
                set: { if !$0 { state.errorMessage = nil } }
            )
        ) {
            Button(settings.tr("common.ok"), role: .cancel) {}
        } message: {
            Text(state.errorMessage ?? "")
        }
    }

    private var roundedLayout: some View {
        GeometryReader { geometry in
            let previewFits = geometry.size.width >= 772
            let compact = geometry.size.width < 680 && state.document != nil && state.composer == nil
            let showPreview = settings.showPreviewPane && previewFits && state.composer?.items.isEmpty != true
            let showsWorkspace = state.composer != nil || (state.document != nil && !state.isLoading)
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    if showsWorkspace {
                        workspaceTitle
                    }
                    Spacer(minLength: 4)
                    if compact && showsWorkspace {
                        Menu {
                            archiveCommands
                            Divider()
                            settingsLink
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.system(size: 15))
                        }
                        .labelStyle(.titleAndIcon)
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .frame(width: 30)
                        .accessibilityLabel(settings.tr("browser.more"))
                    } else {
                        if showsWorkspace && state.composer == nil {
                            archiveCommands
                            Divider().frame(height: 16).padding(.horizontal, 3)
                        }
                        settingsLink
                    }
                    TaskListButton()
                    if showsWorkspace {
                        previewButton(showPreview: showPreview, previewFits: previewFits)
                        if state.composer != nil {
                            Button(settings.tr("common.cancel"), action: state.cancelComposer)
                                .buttonStyle(ArchiveChromeButtonStyle())
                        } else {
                            browserActions
                        }
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(ArchiveChromeButtonStyle(iconOnly: true))
                .padding(.leading, 82)
                .padding(.trailing, 14)
                .frame(height: 50)
                .background(WindowDragSurface())

                if let composer = state.composer {
                    WorkspacePanes(showPreview: showPreview) {
                        ComposerView(composer: composer)
                    } preview: {
                        PreviewPane(title: state.previewURL?.lastPathComponent, showsSpaceHint: true)
                    }
                } else if state.isLoading {
                    ProgressView(settings.tr("loading.reading_archive"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let document = state.document {
                    ArchiveBrowserView(document: document, showPreview: showPreview)
                        .id(document.url)
                } else {
                    WelcomeView()
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 520, minHeight: 360)
        .navigationTitle((state.composer?.destination ?? state.document?.url)?.lastPathComponent ?? "HiZip")
    }

    private var settingsLink: some View {
        SettingsLink {
            Label(settings.tr("settings.title"), systemImage: "gearshape")
        }
        .help(settings.tr("settings.title"))
    }

    @ViewBuilder private var archiveCommands: some View {
        Button { state.showImporter = true } label: {
            Label(settings.tr("menu.open_archive"), systemImage: "folder")
        }
        .help(settings.tr("menu.open_archive"))
        .disabled(state.isEditingArchive)
        Button(action: state.newArchive) {
            Label(settings.tr("welcome.new_archive"), systemImage: "plus.square")
        }
        .help(settings.tr("welcome.new_archive"))
        .disabled(state.isEditingArchive)
    }

    @ViewBuilder private var workspaceTitle: some View {
        if let url = state.composer?.destination ?? state.document?.url {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if state.composer?.password != nil || (state.composer == nil && state.document?.hasEncryptedEntries == true) {
                        Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                            .accessibilityLabel(settings.tr("archive.encrypted"))
                    }
                    Text(url.lastPathComponent).font(.headline)
                }
                if state.composer != nil {
                    Text(settings.tr("composer.save_to", url.deletingLastPathComponent().path(percentEncoded: false)))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .help(url.path(percentEncoded: false))
        }
    }

    private func previewButton(showPreview: Bool, previewFits: Bool) -> some View {
        Button {
            if previewFits {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    settings.showPreviewPane.toggle()
                }
            } else {
                state.toggleQuickLookPanel()
            }
        } label: {
            Label(settings.tr("browser.preview"), systemImage: previewFits ? "sidebar.right" : "magnifyingglass")
        }
        .buttonStyle(ArchiveChromeButtonStyle(iconOnly: true, emphasized: showPreview))
        .disabled(previewFits ? state.composer?.items.isEmpty == true : state.previewURL == nil && !QuickLookPanelController.shared.isVisible)
        .accessibilityAddTraits(showPreview ? .isSelected : [])
        .help(settings.tr(previewFits ? "settings.show_preview_pane" : "browser.quick_look"))
    }

    private var browserActions: some View {
        HStack(spacing: 6) {
            if state.document?.isEditable == true {
                Button {
                    ArchiveEditPanels.add { state.editArchive(.add($0, into: nil)) }
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(ArchiveChromeButtonStyle(iconOnly: true))
                .accessibilityLabel(settings.tr("edit.add"))
                .help(settings.tr("edit.add"))
            }

            extractActions
        }
        .fixedSize()
        .disabled(state.isEditingArchive)
    }

    private var extractActions: some View {
        let selected = !state.selection.isEmpty
        let label = selected ? settings.tr("browser.extract_count", Int64(state.selection.count)) : settings.tr("sidebar.extract_all")
        return HStack(spacing: 0) {
            Button {
                state.extractWithPanel(paths: selected ? Array(state.selection) : nil)
            } label: {
                Text(label).fontWeight(.semibold)
            }
            .buttonStyle(ArchiveChromeButtonStyle(primary: true))
            Rectangle().fill(.white.opacity(0.35)).frame(width: 1, height: 16)

            Menu {
                Button(settings.tr("sidebar.extract_all")) { state.extractWithPanel() }
                Button(settings.tr("sidebar.extract_selected")) { state.extractWithPanel(paths: Array(state.selection)) }
                    .disabled(!selected)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 30)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel(settings.tr("browser.extract_options"))
            .help(settings.tr("browser.extract_options"))
        }
        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .opacity(state.isEditingArchive ? 0.5 : 1)
    }
}

struct ArchiveChromeButtonStyle: ButtonStyle {
    var iconOnly = false
    var emphasized = false
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        ChromeLabel(configuration: configuration, iconOnly: iconOnly, emphasized: emphasized, primary: primary)
    }

    private struct ChromeLabel: View {
        let configuration: Configuration
        let iconOnly: Bool
        let emphasized: Bool
        let primary: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
            configuration.label
                .font(.system(size: iconOnly ? 15 : 12, weight: primary ? .semibold : .medium))
                .foregroundStyle(primary ? Color.white : emphasized ? Color.accentColor : Color.primary.opacity(iconOnly ? 0.78 : 1))
                .padding(.horizontal, iconOnly ? 0 : 12)
                .frame(minWidth: 30, minHeight: 30)
                .background {
                    if primary { shape.fill(Color.accentColor) }
                    shape.fill((primary ? Color.black : .primary).opacity(strength))
                }
                .contentShape(shape)
                .opacity(enabled ? 1 : 0.4)
                .onHover { hovered = $0 }
        }

        private var strength: Double {
            if enabled && configuration.isPressed { return 0.16 }
            if enabled && hovered { return 0.1 }
            if emphasized { return 0.08 }
            return iconOnly || primary ? 0 : 0.055
        }
    }
}

// Keep the native window and traffic lights above the shared workspace.
struct ArchiveWindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> ChromeView { ChromeView() }
    func updateNSView(_ view: ChromeView, context: Context) {}

    final class ChromeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                window.titlebarSeparatorStyle = .none
                window.titlebarAppearsTransparent = true
                ArchiveWindowChrome.migrateWindowSizeIfNeeded(window)
            }
        }
    }

    private static func migrateWindowSizeIfNeeded(_ window: NSWindow) {
        let key = "didMigrateWindowSize1200x760"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)

        let target = NSSize(width: 1200, height: 760)
        let visibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        let size = NSSize(
            width: min(target.width, max(520, visibleFrame.width - 40)),
            height: min(target.height, max(360, visibleFrame.height - 40))
        )
        let contentSize = window.contentRect(forFrameRect: window.frame).size
        guard contentSize.width < size.width || contentSize.height < size.height else { return }
        window.setContentSize(size)
        window.center()
    }
}

private struct WindowDragSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}
