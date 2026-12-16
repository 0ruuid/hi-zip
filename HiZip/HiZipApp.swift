import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        sender.activationPolicy() != .accessory && !AppSettings.shared.hasWheelKeyboardTrigger &&
            !ArchiveWheelController.shared.isPresentingWorkspace &&
            !ArchiveWheelController.shared.isVisible
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        QuickActionServiceProvider.shared.defaultLaunch = (notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool) ?? true
        ArchiveWheelShortcut.shared.configure()
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(windowDidBecomeKey), name: NSWindow.didBecomeKeyNotification, object: nil)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        ArchiveWheelShortcut.shared.configure()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showInDock(sender)
        return true
    }

    @objc private func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window.styleMask.contains(.titled) else { return }
        // AppKit posts willClose before the window leaves the screen.
        DispatchQueue.main.async {
            guard NSApp.activationPolicy() == .regular, AppSettings.shared.hasWheelKeyboardTrigger,
                  !ArchiveWheelController.shared.isPresentingWorkspace,
                  !NSApp.windows.contains(where: { $0.styleMask.contains(.titled) && ($0.isVisible || $0.isMiniaturized) }) else { return }
            NSApp.setActivationPolicy(.accessory)
        }
    }

    @objc private func windowDidBecomeKey(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window.styleMask.contains(.titled),
              !(window is NSPanel) else { return }
        showInDock(NSApp)
    }

    private func showInDock(_ application: NSApplication) {
        if application.activationPolicy() == .accessory {
            application.setActivationPolicy(.regular)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.cleanStaleTempDirectories()
    }
}

private struct ArchiveWorkspaceKey: FocusedValueKey {
    typealias Value = AppState
}

private extension FocusedValues {
    var archiveWorkspace: AppState? {
        get { self[ArchiveWorkspaceKey.self] }
        set { self[ArchiveWorkspaceKey.self] = newValue }
    }
}

private struct ArchiveWindowRoot: View {
    @State private var state = AppState()
    var wheelRequestID: String? = nil

    var body: some View {
        ContentView()
            .task(id: wheelRequestID) {
                if let wheelRequestID { ArchiveWheelController.shared.handle(wheelRequestID, in: state) }
            }
            .environment(state)
            .focusedSceneValue(\.archiveWorkspace, canStartArchive ? state : nil)
    }

    private var canStartArchive: Bool {
        state.composer == nil && !state.isLoading && !state.isEditingArchive
    }
}

private struct ArchiveCommands: Commands {
    let settings: AppSettings
    @FocusedValue(\.archiveWorkspace) private var workspace
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // Commands have the scene environment even on a windowless Services launch.
        let openWindow = openWindow
        let _ = ArchiveWheelController.shared.openWorkspace = { openWindow(id: "archive-workspace", value: $0) }
        CommandGroup(replacing: .newItem) {
            Button(settings.tr("welcome.new_archive")) { workspace?.newArchive() }
                .keyboardShortcut("n")
                .disabled(workspace == nil)

            Button(settings.tr("menu.open_archive")) {
                workspace?.showImporter = true
            }
            .keyboardShortcut("o")
            .disabled(workspace == nil)
        }
    }
}

@main
struct HiZipApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var quickActionState: AppState
    @State private var settings = AppSettings.shared

    init() {
        Self.applyAppearance(AppSettings.shared.appearance)
        AppState.cleanStaleTempDirectories()
        let state = AppState()
        _quickActionState = State(wrappedValue: state)
        QuickActionServiceProvider.shared.state = state
        QuickActionServiceProvider.shared.appLaunchedAt = Date()
        NSApplication.shared.servicesProvider = QuickActionServiceProvider.shared
        NSUpdateDynamicServices()
    }

    var body: some Scene {
        WindowGroup(id: "archive-workspace", for: String.self) { $requestID in
            ArchiveWindowRoot(wheelRequestID: requestID)
                .environment(settings)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 760)
        .onChange(of: settings.showTaskHUD) {
            TaskHUD.shared.refreshVisibility()
        }
        .onChange(of: settings.appearance) { _, appearance in
            Self.applyAppearance(appearance)
        }
        .commands {
            ArchiveCommands(settings: settings)
        }
        Settings {
            SettingsView()
                .environment(settings)
        }
    }

    // Set the app appearance so SwiftUI and AppKit share the same setting.
    private static func applyAppearance(_ appearance: AppSettings.Appearance) {
        switch appearance {
        case .system: NSApplication.shared.appearance = nil
        case .light: NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .dark: NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
