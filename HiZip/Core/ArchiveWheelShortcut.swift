import AppKit
import ApplicationServices
import Carbon
import os

private let wheelShortcutLog = Logger(subsystem: "com.hiusers.hizip.app", category: "ArchiveWheelShortcut")

@MainActor
final class ArchiveWheelShortcut {
    static let shared = ArchiveWheelShortcut()

    private static let hotKeyID = EventHotKeyID(signature: 0x485A5752, id: 1) // HZWR
    private var eventTap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var tapGeneration: UInt = 0
    private var hotKey: EventHotKeyRef?
    private var hotKeyHandler: EventHandlerRef?
    private var activationObserver: Any?
    private var taps = ArchiveWheelDoubleTap()
    private var trigger = ArchiveWheelTrigger.off
    private var shortcut: ArchiveWheelKey?
    private var selectionTask: Task<Void, Never>?

    func configure() {
        let settings = AppSettings.shared
        if settings.wheelTrigger != trigger || settings.wheelShortcut != shortcut {
            taps.reset()
            selectionTask?.cancel()
        }
        trigger = settings.wheelTrigger
        shortcut = settings.wheelShortcut
        if !settings.hasWheelKeyboardTrigger || !AXIsProcessTrusted() {
            stopModifierTap()
            if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
            activationObserver = nil
            removeHotKey()
            if let hotKeyHandler { RemoveEventHandler(hotKeyHandler) }
            hotKeyHandler = nil
            selectionTask?.cancel()
            return
        }
        if activationObserver == nil {
            activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.taps.reset()
                    self?.updateModifierTap()
                    self?.updateHotKey()
                }
            }
        }
        updateModifierTap()
        updateHotKey()
    }

    private func updateModifierTap() {
        guard trigger != .off, AXIsProcessTrusted() else { stopModifierTap(); return }
        if let eventTap {
            if !CGEvent.tapIsEnabled(tap: eventTap) { CGEvent.tapEnable(tap: eventTap, enable: true) }
            return
        }
        let mask = [CGEventType.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
            .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        // Return the event immediately. Doing AX or window work inside a tap can
        // stall the input stream and cause WindowServer to disable the tap.
        tapGeneration &+= 1
        let context = UnsafeMutableRawPointer(bitPattern: tapGeneration)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
            let generation = UInt(bitPattern: context)
            // Disabled notifications can have a null event even though the Swift
            // callback imports it as non-optional.
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                DispatchQueue.main.async { ArchiveWheelShortcut.shared.recoverModifierTap(generation: generation) }
                return nil
            }
            let code = type == .flagsChanged ? UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode)) : 0
            let flags = type == .flagsChanged ? UInt(event.flags.rawValue) : 0
            let time = TimeInterval(event.timestamp) / 1_000_000_000
            let repeated = type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            DispatchQueue.main.async {
                let shortcut = ArchiveWheelShortcut.shared
                guard shortcut.tapGeneration == generation else { return }
                shortcut.receive(type, keyCode: code, flags: NSEvent.ModifierFlags(rawValue: flags), time: time, repeated: repeated)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: context), let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            wheelShortcutLog.error("Modifier event tap unavailable")
            return
        }
        eventTap = tap
        tapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        wheelShortcutLog.info("Modifier event tap enabled")
    }

    private func recoverModifierTap(generation: UInt) {
        guard generation == tapGeneration else { return }
        taps.reset()
        wheelShortcutLog.info("Re-enabling modifier event tap")
        updateModifierTap()
    }

    private func stopModifierTap() {
        guard let eventTap else { return }
        tapGeneration &+= 1
        taps.reset()
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        CFMachPortInvalidate(eventTap)
        tapSource = nil
        self.eventTap = nil
    }

    func canAssign(_ key: ArchiveWheelKey) -> Bool {
        if key == shortcut, hotKey != nil { return true }
        guard let probe = register(key) else { return false }
        UnregisterEventHotKey(probe)
        return true
    }

    private func updateHotKey() {
        removeHotKey()
        guard let shortcut, AXIsProcessTrusted(),
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else { return }
        if hotKeyHandler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                guard let event else { return OSStatus(eventNotHandledErr) }
                var received = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &received) == noErr,
                      received.signature == 0x485A5752, received.id == 1 else { return OSStatus(eventNotHandledErr) }
                Task { @MainActor in ArchiveWheelShortcut.shared.showFinderSelection() }
                return noErr
            }, 1, &event, nil, &hotKeyHandler)
            guard result == noErr else { return }
        }
        hotKey = register(shortcut)
    }

    private func register(_ key: ArchiveWheelKey) -> EventHotKeyRef? {
        let flags = NSEvent.ModifierFlags(rawValue: key.modifiers)
        let modifiers = [(NSEvent.ModifierFlags.command, cmdKey), (.option, optionKey), (.shift, shiftKey), (.control, controlKey)]
            .reduce(UInt32(0)) { $0 | (flags.contains($1.0) ? UInt32($1.1) : 0) }
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(key.keyCode), modifiers, Self.hotKeyID, GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &ref)
        return status == noErr ? ref : nil
    }

    private func removeHotKey() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
    }

    private func receive(_ type: CGEventType, keyCode: UInt16, flags: NSEvent.ModifierFlags, time: TimeInterval, repeated: Bool) {
        if let selectionTask {
            if type != .flagsChanged && !repeated { selectionTask.cancel() }
            return
        }
        guard type == .flagsChanged, let down = trigger.pressState(keyCode: keyCode, flags: flags),
              !ArchiveWheelController.shared.isVisible,
              NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else {
            taps.reset()
            return
        }
        if taps.update(isDown: down, at: time, interval: NSEvent.doubleClickInterval) {
            wheelShortcutLog.info("Modifier double-tap recognized")
            showFinderSelection()
        }
    }

    private func showFinderSelection() {
        guard selectionTask == nil, !ArchiveWheelController.shared.isVisible, AXIsProcessTrusted(),
              let finder = NSWorkspace.shared.frontmostApplication,
              finder.bundleIdentifier == "com.apple.finder" else { return }
        taps.reset()
        let pid = finder.processIdentifier
        selectionTask = Task {
            let urls = await Task.detached(priority: .userInitiated) { FinderWheelSelection.urls(pid: pid) }.value
            selectionTask = nil
            guard !Task.isCancelled,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
            ArchiveWheelController.shared.show(urls)
        }
    }
}

private enum FinderWheelSelection {
    static func urls(pid: pid_t) -> [URL] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        // Start at the focused view, not every column in the window: ancestor columns
        // can retain an unrelated highlighted folder while the user selects files.
        guard let focused = value(app, kAXFocusedUIElementAttribute) ?? value(app, kAXFocusedWindowAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return [] }
        var element = unsafeDowncast(focused, to: AXUIElement.self)
        var focusedItem: URL?
        for _ in 0..<9 {
            for attribute in [kAXSelectedRowsAttribute, kAXSelectedChildrenAttribute, kAXSelectedCellsAttribute] {
                guard let elements = value(element, attribute) as? [AXUIElement], !elements.isEmpty else { continue }
                let urls = elements.compactMap { fileURL($0, remainingDepth: 3) }
                return urls.count == elements.count ? urls : []
            }
            if focusedItem == nil, value(element, kAXSelectedAttribute) as? Bool == true {
                focusedItem = fileURL(element, remainingDepth: 0)
            }
            if let role = value(element, kAXRoleAttribute) as? String,
               role == kAXTextFieldRole || role == kAXTextAreaRole || role == kAXSheetRole { return [] }
            guard let parent = value(element, kAXParentAttribute) else { break }
            guard CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            element = unsafeDowncast(parent, to: AXUIElement.self)
        }
        return focusedItem.map { [$0] } ?? []
    }

    private static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result
    }

    private static func fileURL(_ element: AXUIElement, remainingDepth: Int) -> URL? {
        let attribute = value(element, kAXURLAttribute)
        if let url = attribute as? URL ?? (attribute as? String).flatMap(URL.init(string:)), url.isFileURL {
            return url
        }
        guard remainingDepth > 0, let children = value(element, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        let urls = Set(children.compactMap { fileURL($0, remainingDepth: remainingDepth - 1) })
        return urls.count == 1 ? urls.first : nil
    }
}
