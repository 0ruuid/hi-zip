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

// A fixed-size preview slides out without recreating the outline beside it.
struct WorkspacePanes<Content: View, Preview: View>: View {
    let showPreview: Bool
    @ViewBuilder let content: () -> Content
    @ViewBuilder let preview: () -> Preview

    var body: some View {
        HStack(spacing: 0) {
            content()
            HStack(spacing: 0) {
                Divider()
                preview()
            }
            .frame(width: 252)
            .frame(width: showPreview ? 252 : 0, alignment: .leading)
            .clipped()
            .allowsHitTesting(showPreview)
            .accessibilityHidden(!showPreview)
        }
    }
}

struct PreviewPane: View {
    var title: String?
    var showsSpaceHint = false
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(settings.tr("browser.preview"))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let title {
                Text((title as NSString).lastPathComponent)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(title)
            }
            preview
            if showsSpaceHint && settings.quickLookWithSpace && state.previewURL != nil && !state.isPreparingPreview {
                Text(settings.tr("browser.quick_look_space"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(12)
    }

    private var preview: some View {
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
    }
}
