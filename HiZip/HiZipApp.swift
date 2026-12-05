import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        sender.activationPolicy() != .accessory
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

    var body: some View {
        ContentView()
            .environment(state)
            .focusedSceneValue(\.openArchiveAction) {
                state.showImporter = true
            }
    }
}

private struct ArchiveCommands: Commands {
    let settings: AppSettings
    @FocusedValue(\.openArchiveAction) private var openArchive

    var body: some Commands {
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
        WindowGroup {
            ArchiveWindowRoot()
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
