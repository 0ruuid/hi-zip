import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sidebarVisible = true
    @State private var sidebarPopover = false
    @State private var dropTargeted = false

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
        .onChange(of: state.composer != nil) {
            dropTargeted = false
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
            let width = geometry.size.width
            let showSidebar = sidebarVisible && width >= 700
            let previewFits = width >= 772
            let showPreview = settings.showPreviewPane && previewFits && (!showSidebar || width >= 948)
            let showsWorkspace = state.composer != nil || (state.document != nil && !state.isLoading)
            let title = (state.composer?.destination ?? state.document?.url)?.lastPathComponent ?? "HiZip"
            let surface = RoundedRectangle(cornerRadius: 11, style: .continuous)

            HStack(spacing: 0) {
                SidebarView()
                    .frame(width: 176)
                    .frame(width: showSidebar ? 176 : 0, alignment: .trailing)
                    .clipped()
                    .allowsHitTesting(showSidebar)
                    .accessibilityHidden(!showSidebar)

                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        sidebarButton(showSidebar: showSidebar, fits: width >= 700)

                        Text(title)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(title)
                        Spacer(minLength: 0)

                        if showsWorkspace {
                            let compact = width < 650
                            if state.composer == nil {
                                Button {
                                    state.showImporter = true
                                } label: {
                                    actionLabel(settings.tr("browser.open"), icon: "folder", compact: compact)
                                }
                                .buttonStyle(ArchiveChromeButtonStyle(iconOnly: compact))
                                .help(settings.tr("menu.open_archive"))
                                .disabled(state.isEditingArchive)
                            }
                            previewButton(showPreview: showPreview, previewFits: previewFits,
                                          showSidebar: showSidebar, bothFit: width >= 948, compact: compact)
                            if state.composer != nil {
                                Button(settings.tr("common.cancel"), action: state.cancelComposer)
                                    .buttonStyle(ArchiveChromeButtonStyle())
                            } else {
                                browserActions
                            }
                        }
                    }
                    .padding(.leading, showSidebar ? 12 : 76)
                    .padding(.trailing, 12)
                    .frame(height: 41)
                    .background(WindowDragSurface())
                    .overlay(alignment: .bottom) {
                        if showsWorkspace { Divider() }
                    }

                    ZStack {
                        if let composer = state.composer {
                            WorkspacePanes(showPreview: showPreview) {
                                ComposerView(composer: composer)
                            } preview: {
                                PreviewPane(title: state.previewURL?.lastPathComponent, showsSpaceHint: true)
                            }
                        } else if state.isLoading {
                            ProgressView(settings.tr("loading.reading_archive"))
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .transition(.opacity)
                        } else if let document = state.document {
                            ArchiveBrowserView(document: document, showPreview: showPreview)
                                .id(document.url)
                                .transition(.identity)
                                .zIndex(1)
                        } else {
                            WelcomeView(dropTargeted: dropTargeted)
                                .transition(.opacity)
                        }
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: state.isLoading)
                }
                .background(Color(white: colorScheme == .dark ? 0.135 : 0.98))
                .clipShape(surface)
                .contentShape(surface)
                .onDrop(
                    of: state.document == nil && state.composer == nil ? [.fileURL] : [],
                    isTargeted: $dropTargeted,
                    perform: openDroppedArchive
                )
                .overlay {
                    surface.strokeBorder(.primary.opacity(dropTargeted ? 0.42 : 0), lineWidth: 2)
                        .animation(dropTargeted || reduceMotion ? nil : .easeOut(duration: 0.10), value: dropTargeted)
                        .allowsHitTesting(false)
                }
                .padding([.top, .trailing, .bottom], 6)
                .padding(.leading, showSidebar ? 0 : 6)
            }
            .background(Color(white: colorScheme == .dark ? 0.20 : 0.84))
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 520, minHeight: 360)
        .navigationTitle((state.composer?.destination ?? state.document?.url)?.lastPathComponent ?? "HiZip")
    }

    private var panelAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.18)
    }

    private func sidebarButton(showSidebar: Bool, fits: Bool) -> some View {
        Button {
            if fits {
                withAnimation(panelAnimation) { sidebarVisible.toggle() }
            } else {
                sidebarPopover.toggle()
            }
        } label: {
            Image(systemName: "sidebar.left")
        }
        .buttonStyle(ArchiveChromeButtonStyle(iconOnly: true, emphasized: showSidebar || sidebarPopover))
        .accessibilityLabel(settings.tr("browser.sidebar"))
        .accessibilityAddTraits(showSidebar || sidebarPopover ? .isSelected : [])
        .help(settings.tr("browser.sidebar"))
        .popover(isPresented: $sidebarPopover, arrowEdge: .bottom) {
            SidebarView(topInset: 10)
                .frame(width: 220, height: 210)
        }
        .onChange(of: fits) { sidebarPopover = false }
    }

    private func previewButton(showPreview: Bool, previewFits: Bool, showSidebar: Bool, bothFit: Bool, compact: Bool) -> some View {
        Button {
            if previewFits {
                withAnimation(panelAnimation) {
                    if !showPreview && showSidebar && !bothFit { sidebarVisible = false }
                    settings.showPreviewPane = !showPreview
                }
            } else {
                state.toggleQuickLookPanel()
            }
        } label: {
            actionLabel(settings.tr("browser.preview"), icon: previewFits ? "sidebar.right" : "magnifyingglass", compact: compact)
        }
        .buttonStyle(ArchiveChromeButtonStyle(iconOnly: compact, emphasized: showPreview))
        .disabled(!previewFits && state.previewURL == nil && !QuickLookPanelController.shared.isVisible)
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

    @ViewBuilder private func actionLabel(_ title: String, icon: String, compact: Bool) -> some View {
        if compact {
            Label(title, systemImage: icon).labelStyle(.iconOnly)
        } else {
            Label(title, systemImage: icon).labelStyle(.titleAndIcon)
        }
    }

    private var extractActions: some View {
        let selected = !state.selection.isEmpty
        let label = selected ? settings.tr("browser.extract_count", Int64(state.selection.count)) : settings.tr("sidebar.extract_all")
        return HStack(spacing: 1) {
            Button {
                state.extractWithPanel(paths: selected ? Array(state.selection) : nil)
            } label: {
                Text(label).fontWeight(.semibold)
            }
            .buttonStyle(ArchiveChromeButtonStyle(emphasized: true))

            Menu {
                Button(settings.tr("sidebar.extract_all")) { state.extractWithPanel() }
                Button(settings.tr("sidebar.extract_selected")) { state.extractWithPanel(paths: Array(state.selection)) }
                    .disabled(!selected)
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 25, height: 27)
                    .background(.primary.opacity(0.08), in: Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel(settings.tr("browser.extract_options"))
            .help(settings.tr("browser.extract_options"))
        }
    }

    private func openDroppedArchive(_ providers: [NSItemProvider]) -> Bool {
        guard state.document == nil, state.composer == nil, let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in state.open(url: url) }
        }
        return true
    }
}

struct ArchiveChromeButtonStyle: ButtonStyle {
    var iconOnly = false
    var emphasized = false

    func makeBody(configuration: Configuration) -> some View {
        ChromeLabel(configuration: configuration, iconOnly: iconOnly, emphasized: emphasized)
    }

    private struct ChromeLabel: View {
        let configuration: Configuration
        let iconOnly: Bool
        let emphasized: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 12))
                .padding(.horizontal, iconOnly ? 0 : 10)
                .frame(minWidth: 28, minHeight: 28)
                .background(.primary.opacity(strength), in: Capsule())
                .contentShape(Capsule())
                .opacity(enabled ? 1 : 0.45)
                .onHover { hovered = $0 }
        }

        private var strength: Double {
            if configuration.isPressed { return 0.18 }
            if enabled && hovered { return emphasized ? 0.16 : 0.12 }
            return emphasized ? 0.12 : 0.065
        }
    }
}

// Keep the native window and traffic lights above the shared workspace.
private struct ArchiveWindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> ChromeView { ChromeView() }
    func updateNSView(_ view: ChromeView, context: Context) {}

    final class ChromeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                window.titlebarSeparatorStyle = .none
            }
        }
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
