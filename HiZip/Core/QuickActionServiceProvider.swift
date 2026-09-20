import AppKit
import os.log

private let logger = Logger(subsystem: "com.hiusers.hizip.app", category: "QuickAction")

final class QuickActionServiceProvider: NSObject {
    static let shared = QuickActionServiceProvider()

    weak var state: AppState?
    var appLaunchedAt = Date.distantPast

    private var isHeadlessLaunch: Bool {
        Date().timeIntervalSince(appLaunchedAt) < 5
            && !NSApp.windows.contains { $0.isVisible }
    }

    @objc func compressWithHiZip(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        handle(pboard, activate: false) { state, urls in
            state.quickActionCompress(urls)
        }
    }

    @objc func extractWithHiZip(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        handle(pboard, activate: false) { state, urls in
            let archives = urls.filter {
                !((try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false)
            }
            state.quickActionExtract(archives)
        }
    }

    private func handle(_ pboard: NSPasteboard, activate: Bool, action: @MainActor @escaping (AppState, [URL]) -> Void) {
        var urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if urls.isEmpty, let paths = pboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            urls = paths.map { URL(fileURLWithPath: $0) }
        }
        guard !urls.isEmpty else { return }
        Task { @MainActor in
            guard let state else { return }
            if activate { NSApp.activate(ignoringOtherApps: true) }
            let headless = isHeadlessLaunch
            logger.notice("service action, urls=\(urls.count), headless=\(headless)")
            if headless {
                NSApp.setActivationPolicy(.accessory)
                closeAllWindowsSoon()
            }
            action(state, urls)
            if headless {
                quitWhenTasksFinish(state)
            }
        }
    }

    @MainActor
    private func closeAllWindowsSoon() {
        NSApp.windows.forEach { $0.close() }
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            NSApp.windows.forEach { $0.close() }
        }
    }

    @MainActor
    private func quitWhenTasksFinish(_ state: AppState) {
        Task {
            var idleSince: Date?
            while NSApp.activationPolicy() == .accessory {
                let running = state.tasks.contains {
                    if case .running = $0.status { return true }
                    return false
                }
                let busy = running || state.isLoading || state.isPreparingPreview || NSApp.modalWindow != nil
                let userWindow = NSApp.windows.contains { $0.isVisible && !($0 is NSPanel) }
                if userWindow { return }
                if busy {
                    idleSince = nil
                } else {
                    if idleSince == nil { idleSince = Date() }
                    if Date().timeIntervalSince(idleSince!) >= 5 {
                        logger.notice("headless quit after idle timeout")
                        NSApp.terminate(nil)
                        return
                    }
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}
