import AppKit
import ApplicationServices
import SwiftUI

struct ArchiveWheelSettings: View {
    private enum Recording { case shortcut, modifier }

    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @State private var previewSelection = ArchiveWheelSelection()
    @State private var trusted = AXIsProcessTrusted()
    @State private var recording: Recording?
    @State private var modifierDown: ArchiveWheelTrigger?
    @State private var recorder: Any?
    @State private var shortcutUnavailable = false
    @State private var invalidShortcut = false

    var body: some View {
        HStack(spacing: 24) {
            ArchiveWheelView(title: "HiZip", available: Set(ArchiveWheelAction.allCases),
                             selection: previewSelection, pick: { _ in }, cancel: {})
                .scaleEffect(0.63)
                .frame(width: 192, height: 192)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 12) {
                SettingsGroup(title: settings.tr("settings.archiveWheel")) {
                    SettingsRow {
                        shortcutRow("wheel.settings_shortcut", kind: .shortcut, keys: settings.wheelShortcut?.keycaps ?? []) {
                            settings.wheelShortcut = nil
                        }
                    }
                    Divider()
                    SettingsRow {
                        shortcutRow("wheel.settings_double_tap", kind: .modifier, keys: modifierKeycaps) {
                            settings.wheelTrigger = .off
                        }
                    }
                }
                if let recording {
                    Text(settings.tr(recordingHint(recording)))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                } else if settings.hasWheelKeyboardTrigger && !trusted {
                    SettingsGroup {
                        SettingsRow(title: settings.tr("wheel.permission_hint")) {
                            Button(settings.tr("wheel.permission_button"), action: requestPermission)
                        }
                    }
                }
            }
        }
        .onChange(of: settings.wheelTrigger) { refresh() }
        .onChange(of: settings.wheelShortcut) { refresh() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { refresh() }
            else { stopRecording() }
        }
        .onDisappear { stopRecording() }
    }

    private func recordingHint(_ kind: Recording) -> String {
        if shortcutUnavailable { return "wheel.shortcut_unavailable" }
        if invalidShortcut { return "wheel.shortcut_invalid" }
        return kind == .shortcut ? "wheel.record_shortcut" : "wheel.record_modifier"
    }

    private var modifierKeycaps: [String] {
        let trigger = settings.wheelTrigger
        return trigger == .off ? [] : [settings.tr("wheel.trigger.\(trigger.rawValue)")]
    }

    private func shortcutRow(_ title: String, kind: Recording, keys: [String], clear: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(settings.tr(title)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if recording == kind {
                Text(settings.tr("wheel.recording")).foregroundStyle(.secondary)
            } else if keys.isEmpty {
                Text(settings.tr("wheel.unassigned")).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 3) {
                    ForEach(keys.indices, id: \.self) { i in
                        Text(keys[i])
                            .font(.system(.callout, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    }
                }
                .fixedSize()
                .accessibilityElement(children: .combine)
            }
            Button(settings.tr(recording == kind ? "common.cancel" : "wheel.change")) {
                if recording == kind { stopRecording() } else { startRecording(kind) }
            }
            .accessibilityLabel("\(settings.tr(recording == kind ? "common.cancel" : "wheel.change")) · \(settings.tr(title))")
            if !keys.isEmpty && recording == nil {
                Button {
                    clear()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help(settings.tr("wheel.clear"))
                .accessibilityLabel("\(settings.tr("wheel.clear")) · \(settings.tr(title))")
            }
        }
    }

    private func startRecording(_ kind: Recording) {
        stopRecording()
        recording = kind
        recorder = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            let handled = MainActor.assumeIsolated { record(event) }
            return handled ? nil : event
        }
    }

    private func stopRecording() {
        if let recorder { NSEvent.removeMonitor(recorder) }
        recorder = nil
        modifierDown = nil
        recording = nil
        shortcutUnavailable = false
        invalidShortcut = false
    }

    private func record(_ event: NSEvent) -> Bool {
        guard let recording else { return false }
        if event.type == .keyDown && event.keyCode == 53 { // Escape
            stopRecording()
            return true
        }
        switch recording {
        case .shortcut:
            guard event.type == .keyDown, !event.isARepeat else { return true }
            shortcutUnavailable = false
            guard let key = ArchiveWheelKey(event: event) else {
                invalidShortcut = true
                return true
            }
            guard ArchiveWheelShortcut.shared.canAssign(key) else {
                shortcutUnavailable = true
                return true
            }
            settings.wheelShortcut = key
            stopRecording()
        case .modifier:
            guard event.type == .flagsChanged,
                  let key = ArchiveWheelTrigger.allCases.first(where: { $0.keyCode == event.keyCode }),
                  let down = key.pressState(keyCode: event.keyCode, flags: event.modifierFlags) else {
                modifierDown = nil
                return true
            }
            if down {
                modifierDown = key
            } else if modifierDown == key {
                settings.wheelTrigger = key
                stopRecording()
            }
        }
        return true
    }

    private func refresh() {
        trusted = AXIsProcessTrusted()
        ArchiveWheelShortcut.shared.configure()
    }

    private func requestPermission() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if !AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        refresh()
    }
}
