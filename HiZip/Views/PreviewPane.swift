import SwiftUI
import Quartz

struct QuickLookView: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal)!
        view.autostarts = true
        view.previewItem = url as QLPreviewItem
        return view
    }

    func updateNSView(_ nsView: QLPreviewView, context: Context) {
        if (nsView.previewItem as? URL) != url {
            nsView.previewItem = url as QLPreviewItem
            nsView.refreshPreviewItem()
        }
    }
}

struct PreviewPane: View {
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Group {
            if state.isPreparingPreview {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let url = state.previewURL {
                QuickLookView(url: url)
            } else {
                Text(settings.tr("preview.placeholder"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 220)
        .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 360)
    }
}
