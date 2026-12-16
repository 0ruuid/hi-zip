import AppKit

/// Both archive modes use the same key bindings and editing menu.
final class WorkspaceOutlineView: NSOutlineView {
    var onSpace: (() -> Bool)?
    var onRename: (() -> Bool)?
    var onDelete: (() -> Bool)?
    var menuProvider: ((Int) -> NSMenu?)?

    func beginRename(name: String, isFolder: Bool, commit: @escaping (String) -> Void) -> Bool {
        let row = selectedRow
        guard row >= 0, numberOfSelectedRows == 1 else { return false }
        scrollRowToVisible(row)
        guard let cell = view(atColumn: 0, row: row, makeIfNecessary: true) as? WorkspaceNameCell else { return false }
        return cell.beginRename(name, isFolder: isFolder, commit: commit)
    }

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

/// A label until Return is pressed, so normal selection, dragging and double-clicks
/// still belong to the outline. The editor belongs to the item, not its row index.
final class WorkspaceNameCell: NSTableCellView, NSTextFieldDelegate {
    private weak var outline: NSOutlineView?
    private var editor: NSTextField?
    private var commit: ((String) -> Void)?
    private var original = ""

    static func dequeue(in outline: NSOutlineView) -> WorkspaceNameCell {
        let identifier = NSUserInterfaceItemIdentifier("NameCell")
        if let cell = outline.makeView(withIdentifier: identifier, owner: nil) as? WorkspaceNameCell {
            return cell
        }
        let cell = WorkspaceNameCell()
        cell.outline = outline
        cell.identifier = identifier
        let icon = NSImageView()
        let name = NSTextField(labelWithString: "")
        name.font = .systemFont(ofSize: 14)
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [icon, name] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
        }
        cell.imageView = icon
        cell.textField = name
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 19),
            icon.heightAnchor.constraint(equalToConstant: 19),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            name.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -5),
            name.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    nonisolated static func selectionRange(for name: String, isFolder: Bool) -> NSRange {
        let filename = name as NSString
        let stem = isFolder || filename.pathExtension.isEmpty ? name : filename.deletingPathExtension
        return NSRange(location: 0, length: stem.utf16.count)
    }

    func beginRename(_ name: String, isFolder: Bool, commit: @escaping (String) -> Void) -> Bool {
        guard let window, let label = textField, editor == nil else { return false }
        let field = NSTextField(string: name)
        field.font = label.font
        field.isAutomaticTextCompletionEnabled = false
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.bezelStyle = .roundedBezel
        field.setAccessibilityLabel(AppSettings.shared.tr("menu.rename"))
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: label.leadingAnchor, constant: -4),
            field.trailingAnchor.constraint(equalTo: label.trailingAnchor),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        layoutSubtreeIfNeeded()
        original = name
        self.commit = commit
        editor = field
        label.isHidden = true
        field.delegate = self
        guard window.makeFirstResponder(field), let text = field.currentEditor() as? NSTextView else {
            finish(nil)
            return false
        }
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.setSelectedRange(Self.selectionRange(for: name, isFolder: isFolder))
        return true
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
        switch command {
        case #selector(NSResponder.cancelOperation(_:)):
            finish(nil)
        case #selector(NSResponder.insertNewline(_:)):
            guard (try? ArchiveEditPlan.validName(textView.string)) != nil else {
                NSSound.beep()
                textView.selectAll(nil)
                return true
            }
            finish(textView.string)
        default: return false
        }
        if let outline { window?.makeFirstResponder(outline) }
        return true
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = editor, notification.object as? NSTextField === field else { return }
        let movement = notification.userInfo?["NSTextMovement"] as? Int
        finish(movement == NSTextMovement.cancel.rawValue ? nil : field.stringValue)
    }

    override func prepareForReuse() {
        finish(nil)
        super.prepareForReuse()
    }

    private func finish(_ value: String?) {
        guard let field = editor else { return }
        let action = commit
        commit = nil
        editor = nil
        field.delegate = nil
        field.abortEditing()
        field.removeFromSuperview()
        textField?.isHidden = false
        if let value, value != original, (try? ArchiveEditPlan.validName(value)) != nil {
            action?(value)
        }
    }
}
