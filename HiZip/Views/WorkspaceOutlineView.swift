import AppKit

/// Both archive modes use the same key bindings and editing menu.
final class WorkspaceOutlineView: NSOutlineView {
    var onSpace: (() -> Bool)?
    var onRename: (() -> Bool)?
    var onDelete: (() -> Bool)?
    var menuProvider: ((Int) -> NSMenu?)?

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            let handled: Bool?
            switch event.keyCode {
            case 49: handled = onSpace?()
            case 36, 76: handled = onRename?()
            case 51, 117: handled = onDelete?()
            default: handled = false
            }
            if handled == true { return }
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?(row(at: convert(event.locationInWindow, from: nil))) ?? super.menu(for: event)
    }
}

@MainActor
func addWorkspaceEditItems(to menu: NSMenu, newFolder: @escaping () -> Void, add: @escaping () -> Void,
                           rename: (() -> Void)?, delete: (() -> Void)?) {
    if !menu.items.isEmpty { menu.addItem(.separator()) }
    menu.addItem(WorkspaceMenuItem("menu.new_folder_here", action: newFolder))
    menu.addItem(WorkspaceMenuItem("menu.add_files_here", action: add))
    if rename != nil || delete != nil { menu.addItem(.separator()) }
    if let rename { menu.addItem(WorkspaceMenuItem("menu.rename", action: rename)) }
    if let delete { menu.addItem(WorkspaceMenuItem("menu.remove_from_archive", action: delete)) }
}

private final class WorkspaceMenuItem: NSMenuItem {
    private let run: () -> Void

    init(_ key: String, action: @escaping () -> Void) {
        run = action
        super.init(title: AppSettings.shared.tr(key), action: #selector(performAction), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("Not decoded from a nib") }

    @objc private func performAction() { run() }
}
