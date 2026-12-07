import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        sender.activationPolicy() != .accessory && !AppSettings.shared.hasWheelKeyboardTrigger &&
            !ArchiveWheelController.shared.isPresentingWorkspace &&
            !ArchiveWheelController.shared.isVisible
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        QuickActionServiceProvider.shared.defaultLaunch = (notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool) ?? true
        ArchiveWheelShortcut.shared.configure()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        ArchiveWheelShortcut.shared.configure()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.cleanStaleTempDirectories()
    }
}

private struct OpenArchiveActionKey: FocusedValueKey {
    typealias Value = @MainActor () -> Void
}

extension FocusedValues {
    var openArchiveAction: (@MainActor () -> Void)? {
        get { self[OpenArchiveActionKey.self] }
        set { self[OpenArchiveActionKey.self] = newValue }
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
            .focusedSceneValue(\.openArchiveAction) {
                state.showImporter = true
            }
    }
}

private struct ArchiveCommands: Commands {
    let settings: AppSettings
    @FocusedValue(\.openArchiveAction) private var openArchive
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        // Commands have the scene environment even on a windowless Services launch.
        let openWindow = openWindow
        let _ = ArchiveWheelController.shared.openWorkspace = { openWindow(id: "archive-workspace", value: $0) }
        CommandGroup(replacing: .newItem) {
            Button(settings.tr("menu.open_archive")) {
                openArchive?()
            }
            .keyboardShortcut("o")
            .disabled(openArchive == nil)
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
        UNUserNotificationCenter.current().delegate = NotificationManager.shared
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
        .defaultSize(width: 1100, height: 620)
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
