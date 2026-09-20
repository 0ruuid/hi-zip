import AppKit
import Quartz

@MainActor
final class QuickLookPanelController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookPanelController()

    private var itemURL: URL?

    var isVisible: Bool {
        QLPreviewPanel.shared()?.isVisible ?? false
    }

    func toggle(url: URL?) {
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible {
            panel.orderOut(nil)
            return
        }
        guard let url else { return }
        itemURL = url
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    func update(url: URL?) {
        guard let panel = QLPreviewPanel.shared(), panel.isVisible else { return }
        itemURL = url
        if url == nil {
            panel.orderOut(nil)
        } else {
            panel.reloadData()
        }
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { itemURL == nil ? 0 : 1 }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        MainActor.assumeIsolated { itemURL as QLPreviewItem? }
    }
}
