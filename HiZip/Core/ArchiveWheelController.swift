import AppKit
import SwiftUI

@MainActor
final class ArchiveWheelController: NSObject, NSWindowDelegate {
    static let shared = ArchiveWheelController()

    private let selection = ArchiveWheelSelection()
    private var panel: ArchiveWheelPanel?
    private var outsideClick: Any?
    private var ownsBackgroundLaunch = false
    private var pendingRequest: (id: String, action: ArchiveWheelAction, urls: [URL])?
    private var urls = [URL]()
    private var available = Set<ArchiveWheelAction>()

    var isVisible: Bool { panel?.isVisible == true }
    var isPresentingWorkspace: Bool { pendingRequest != nil }
    var openWorkspace: ((String) -> Void)?

    func show(_ urls: [URL], backgroundLaunch: Bool = false) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty, !isVisible, pendingRequest == nil, NSApp.modalWindow == nil else { return }
        ownsBackgroundLaunch = backgroundLaunch || NSApp.activationPolicy() == .accessory
        self.urls = files
        available = ArchiveWheelAction.available(for: files)
        selection.highlighted = nil
        let title = files.count == 1 ? files[0].lastPathComponent : AppSettings.shared.tr("wheel.item_count", Int64(files.count))
        let size = ArchiveWheelView.size
        let cursor = NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(cursor) } ?? NSScreen.main)?.visibleFrame
        let origin = CGPoint(x: screen.map { min(max(cursor.x - size / 2, $0.minX), $0.maxX - size) } ?? cursor.x - size / 2,
                             y: screen.map { min(max(cursor.y - size / 2, $0.minY), $0.maxY - size) } ?? cursor.y - size / 2)
        let panel = ArchiveWheelPanel(contentRect: CGRect(origin: origin, size: CGSize(width: size, height: size)),
                                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = AppSettings.shared.tr("wheel.title")
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.delegate = self
        panel.keyHandler = { [weak self] in self?.handleKey($0) ?? false }
        panel.hoverHandler = { [weak self] point in self?.highlight(at: point) }
        let host = NSHostingView(rootView: ArchiveWheelView(title: title, available: available, selection: selection,
                                                           pick: { [weak self] in self?.choose($0) },
                                                           cancel: { [weak self] in self?.dismiss() }))
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel
        panel.orderFrontRegardless()
        panel.makeKey()
        if backgroundLaunch {
            DispatchQueue.main.async { [weak self, weak panel] in
                guard let self, let panel, self.panel === panel else { return }
                panel.orderFrontRegardless()
                panel.makeKey()
            }
        }
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss() }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        dismiss()
    }

    private func dismiss(openingWorkspace: Bool = false, runningInBackground: Bool = false) {
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        panel.orderOut(nil)
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
        selection.highlighted = nil
        urls = []
        let backgroundLaunch = ownsBackgroundLaunch
        ownsBackgroundLaunch = false
        if openingWorkspace && NSApp.activationPolicy() == .accessory {
            NSApp.setActivationPolicy(.regular)
        } else if backgroundLaunch && !openingWorkspace && !runningInBackground && !AppSettings.shared.hasWheelKeyboardTrigger {
            // A one-shot Services launch should not leave an idle app in the background.
            Task { @MainActor in
                guard !isVisible, pendingRequest == nil,
                      !NSApp.windows.contains(where: \.isVisible) else { return }
                NSApp.terminate(nil)
            }
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 53: dismiss()
        case 36, 76, 49:
            if !event.isARepeat, let action = selection.highlighted { choose(action) }
        case 126: highlight(.compress) // Up
        case 123: highlight(.browse)   // Left
        case 124: highlight(.extract)  // Right
        case 125, 48: // Down / Tab cycle enabled sectors.
            let actions = ArchiveWheelAction.allCases.filter(available.contains)
            guard !actions.isEmpty else { return true }
            let direction = event.modifierFlags.contains(.shift) ? -1 : 1
            if let selected = selection.highlighted, let index = actions.firstIndex(of: selected) {
                highlight(actions[(index + direction + actions.count) % actions.count])
            } else {
                highlight(direction == 1 ? actions[0] : actions[actions.count - 1])
            }
        default: return false
        }
        return true
    }

    private func highlight(at point: CGPoint) {
        let size = ArchiveWheelView.size
        let bounds = CGRect(x: 0, y: 0, width: size, height: size)
        let topLeftPoint = CGPoint(x: point.x, y: size - point.y)
        selection.highlighted = ArchiveWheelAction.allCases.first {
            available.contains($0) && WheelSector(angle: $0.angle).path(in: bounds).contains(topLeftPoint)
        }
    }

    private func highlight(_ action: ArchiveWheelAction) {
        selection.highlighted = available.contains(action) ? action : nil
    }

    private func choose(_ action: ArchiveWheelAction) {
        guard available.contains(action), !urls.isEmpty else { return }
        let files = urls
        if action == .compress {
            let backgroundLaunch = ownsBackgroundLaunch
            dismiss(runningInBackground: true)
            QuickActionServiceProvider.shared.compress(files, backgroundLaunch: backgroundLaunch)
            return
        }
        guard let openWorkspace else { return }
        let id = UUID().uuidString
        pendingRequest = (id, action, files)
        dismiss(openingWorkspace: true)
        NSApp.activate()
        // Give the panel's key/resign notifications a chance to settle before
        // asking SwiftUI to present a new workspace.
        DispatchQueue.main.async { openWorkspace(id) }
    }

    func handle(_ id: String, in state: AppState) {
        guard let request = pendingRequest, request.id == id else { return }
        pendingRequest = nil
        switch request.action {
        case .compress: QuickActionServiceProvider.shared.compress(request.urls)
        case .extract: state.extractArchivesWithPanel(request.urls)
        case .browse:
            if let url = request.urls.first { state.open(url: url) }
        }
    }
}

private final class ArchiveWheelPanel: NSPanel {
    var keyHandler: ((NSEvent) -> Bool)?
    var hoverHandler: ((CGPoint) -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, keyHandler?(event) == true { return }
        if event.type == .mouseMoved { hoverHandler?(event.locationInWindow) }
        super.sendEvent(event)
    }
}
