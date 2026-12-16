import AppKit
import os.log

private let logger = Logger(subsystem: "com.hiusers.hizip.app", category: "QuickAction")

final class QuickActionServiceProvider: NSObject {
    static let shared = QuickActionServiceProvider()

    weak var state: AppState?
    var appLaunchedAt = Date.distantPast
    var defaultLaunch = true

    private var isHeadlessLaunch: Bool {
        !defaultLaunch && Date().timeIntervalSince(appLaunchedAt) < 5
    }

    @objc func compressWithHiZip(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = Self.fileURLs(from: pboard)
        Task { @MainActor in self.compress(urls) }
    }

    @objc func extractWithHiZip(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = Self.fileURLs(from: pboard)
        Task { @MainActor in self.extract(urls) }
    }

    @objc func showArchiveWheel(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = Self.fileURLs(from: pboard)
        Task { @MainActor in
            // A service can launch the app before SwiftUI creates its first scene.
            let backgroundLaunch = self.isHeadlessLaunch
            ArchiveWheelController.shared.show(urls, backgroundLaunch: backgroundLaunch)
            if backgroundLaunch && ArchiveWheelController.shared.isVisible { self.hideStartupWindows() }
        }
    }

    private static func fileURLs(from pboard: NSPasteboard) -> [URL] {
        var urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if urls.isEmpty, let paths = pboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] {
            urls = paths.map { URL(fileURLWithPath: $0) }
        }
        return urls
    }

    @MainActor
    func compress(_ urls: [URL], backgroundLaunch: Bool = false) {
        guard !urls.isEmpty else { return }
        runInBackground(headless: backgroundLaunch || isHeadlessLaunch) { $0.quickActionCompress(urls) }
    }

    @MainActor
    func extract(_ urls: [URL], backgroundLaunch: Bool = false) {
        let archives = urls.filter {
            (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true
        }
        guard !archives.isEmpty else { return }
        runInBackground(headless: backgroundLaunch || isHeadlessLaunch) { $0.quickActionExtract(archives) }
    }

    @MainActor
    private func runInBackground(headless: Bool, action: (AppState) -> Void) {
        guard let state else { return }
        if headless && !AppSettings.shared.hasWheelKeyboardTrigger {
            NSApp.setActivationPolicy(.accessory)
            hideStartupWindows()
            action(state)
            quitWhenTasksFinish(state)
        } else {
            action(state)
        }
    }

    @MainActor
    private func hideStartupWindows() {
        // Preserve the wheel and any password/authorization dialog. Ordering out a
        // startup window also avoids terminating SwiftUI before the action runs.
        NSApp.windows.filter { !($0 is NSPanel) }.forEach { $0.orderOut(nil) }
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
