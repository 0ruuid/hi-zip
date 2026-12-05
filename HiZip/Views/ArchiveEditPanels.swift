import AppKit

@MainActor
enum ArchiveEditPanels {
    static func add(_ action: ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        if panel.runModal() == .OK { action(panel.urls) }
    }

    static func newFolder(suggestedName: String, occupied: Set<String>) -> String? {
        let settings = AppSettings.shared
        let alert = NSAlert()
        alert.messageText = settings.tr("composer.new_folder")
        alert.informativeText = settings.tr("folder.enter_name")
        alert.addButton(withTitle: settings.tr("folder.create"))
        alert.addButton(withTitle: settings.tr("common.cancel"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = suggestedName
        field.setAccessibilityLabel(settings.tr("folder.enter_name"))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        let taken = Set(occupied.map(ArchiveEditPlan.collisionKey))
        while alert.runModal() == .alertFirstButtonReturn {
            let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            do {
                _ = try ArchiveEditPlan.validName(name)
                guard !taken.contains(ArchiveEditPlan.collisionKey(name)) else { throw ArchiveEditError.conflict(name) }
                return name
            } catch {
                alert.informativeText = error.localizedDescription
            }
        }
        return nil
    }

    static func rename(_ path: String, action: (String) -> Void) {
        let settings = AppSettings.shared
        let alert = NSAlert()
        alert.messageText = settings.tr("menu.rename")
        alert.addButton(withTitle: settings.tr("common.ok"))
        alert.addButton(withTitle: settings.tr("common.cancel"))
        alert.informativeText = path
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = ArchiveEditPlan.name(of: path)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        if alert.runModal() == .alertFirstButtonReturn { action(field.stringValue) }
    }

    static func remove(_ paths: [String], from archiveName: String, action: () -> Void) {
        guard !paths.isEmpty else { return }
        let settings = AppSettings.shared
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = settings.tr("edit.remove_confirm", Int64(paths.count))
        alert.informativeText = settings.tr("edit.remove_detail", archiveName)
        alert.addButton(withTitle: settings.tr("common.cancel"))
        let delete = alert.addButton(withTitle: settings.tr("menu.remove_from_archive"))
        delete.hasDestructiveAction = true
        delete.keyEquivalent = ""
        if alert.runModal() == .alertSecondButtonReturn { action() }
    }
}
