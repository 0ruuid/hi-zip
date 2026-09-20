import SwiftUI

struct ContentView: View {
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        if settings.showPreviewPane {
            NavigationSplitView {
                sidebarColumn
            } content: {
                contentColumn
            } detail: {
                PreviewPane()
            }
        } else {
            NavigationSplitView {
                sidebarColumn
            } detail: {
                contentColumn
            }
        }
    }

    private var sidebarColumn: some View {
        SidebarView()
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 300)
            .onChange(of: settings.showHiddenFiles) {
                state.refreshDocument()
            }
    }

    private var contentColumn: some View {
        @Bindable var state = state
        return Group {
            if let composer = state.composer {
                ComposerView(composer: composer)
            } else if state.isLoading {
                ProgressView(settings.tr("loading.reading_archive"))
            } else if let document = state.document {
                ArchiveBrowserView(document: document)
                    .id(document.url)
            } else {
                WelcomeView()
            }
        }
        .frame(minWidth: 380, minHeight: 360)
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
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard state.composer == nil else { return false }
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    state.open(url: url)
                }
            }
            return true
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
}
