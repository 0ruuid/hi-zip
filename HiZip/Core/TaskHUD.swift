import AppKit
import SwiftUI

/// One non-activating panel shared by document windows and Finder services.
@MainActor
final class TaskHUD: NSObject {
    static let shared = TaskHUD()
    private var panel: NSPanel?
    private var running: [ExtractionTask] = []
    private var current: ExtractionTask?
    private var timeout: Task<Void, Never>?
    private let motion = TaskHUDMotion()
    private var dismissal: UUID?

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(reposition),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func start(_ task: ExtractionTask) {
        running.append(task)
        present(task)
    }

    func finish(_ task: ExtractionTask) {
        guard running.contains(where: { $0.id == task.id }) else { return }
        running.removeAll { $0.id == task.id }
        present(task)
    }

    func cancel(_ id: UUID) {
        running.removeAll { $0.id == id }
        if current?.id == id { present(running.last) }
    }

    func refreshVisibility() {
        present(running.last)
    }

    private func present(_ task: ExtractionTask?) {
        timeout?.cancel()
        timeout = nil
        guard AppSettings.shared.showTaskHUD, let task else {
            dismiss()
            return
        }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        let wasVisible = panel.isVisible
        let isEntering = current == nil || !wasVisible
        if !wasVisible { reposition() }
        dismissal = nil
        current = task
        let view = TaskHUDView(
            task: task,
            motion: motion,
            didMount: { [weak self] in self?.expand() },
            dismiss: { [weak self] in self?.cancel(task.id) }
        )
        if let host = panel.contentView as? TaskHUDHost {
            host.rootView = view
        } else {
            panel.contentView = TaskHUDHost(rootView: view)
        }
        if isEntering {
            panel.ignoresMouseEvents = false
            if !wasVisible {
                panel.orderFrontRegardless()
            } else {
                expand()
            }
        }
        if !task.isRunning {
            let duration: Duration = if case .failed = task.status { .seconds(4) } else { .seconds(2.6) }
            timeout = Task { [weak self] in
                try? await Task.sleep(for: duration)
                guard !Task.isCancelled, let self else { return }
                self.present(self.running.last)
            }
        }
    }

    private func expand() {
        guard current != nil, motion.expansion != 1 else { return }
        let animation: Animation? = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? nil : .spring(duration: 0.38, bounce: 0.29)
        withAnimation(animation) { motion.expansion = 1 }
    }

    private func dismiss() {
        guard current != nil, let panel else { return }
        current = nil
        panel.ignoresMouseEvents = true
        let id = UUID()
        dismissal = id
        let animation: Animation? = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? nil : .spring(duration: 0.30, bounce: 0.07)
        withAnimation(animation, completionCriteria: .logicallyComplete) {
            motion.expansion = 0
        } completion: { [weak self, weak panel] in
            // A new task can reuse the panel before this animation ends.
            guard let self, self.dismissal == id else { return }
            panel?.orderOut(nil)
            panel?.contentView = nil
            self.dismissal = nil
        }
    }

    private func makePanel() -> NSPanel {
        let panel = TaskPanel(contentRect: NSRect(origin: .zero, size: TaskHUDView.size),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        panel.animationBehavior = .none
        return panel
    }

    @objc private func reposition() {
        let pointerScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) }
        guard let panel, let screen = (NSApp.isActive ? NSApp.keyWindow?.screen : nil) ?? pointerScreen ?? NSScreen.main else { return }
        let top = min(screen.visibleFrame.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
        panel.setFrameTopLeftPoint(NSPoint(x: (screen.frame.midX - panel.frame.width / 2).rounded(), y: top - 2))
    }

}

private final class TaskHUDHost: NSHostingView<TaskHUDView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class TaskPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
