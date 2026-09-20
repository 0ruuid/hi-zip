import AppKit
import SwiftUI

final class ArchiveOutlineNSView: NSOutlineView {
    var onSpace: (() -> Void)?
    var menuProvider: ((Int) -> NSMenu?)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 49 {
            onSpace?()
            return
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        return menuProvider?(row(at: point))
    }
}

struct ArchiveOutline: NSViewRepresentable {
    let items: [ArchiveItem]
    @Binding var selection: Set<String>
    var onOpen: (String) -> Void
    var onExtract: ([String]) -> Void
    var onSpace: () -> Void
    var makePromise: (ArchiveItem) -> NSPasteboardWriting?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let outlineView = ArchiveOutlineNSView()
        outlineView.headerView = NSTableHeaderView()
        outlineView.rowHeight = 24
        outlineView.indentationPerLevel = 14
        outlineView.allowsMultipleSelection = true
        outlineView.allowsEmptySelection = true
        outlineView.allowsColumnReordering = false

        let nameColumn = NSTableColumn(identifier: .init("name"))
        nameColumn.title = AppSettings.shared.tr("table.name")
        nameColumn.width = 320
        nameColumn.minWidth = 220
        let sizeColumn = NSTableColumn(identifier: .init("size"))
        sizeColumn.title = AppSettings.shared.tr("table.size")
        sizeColumn.width = 90
        sizeColumn.minWidth = 70
        sizeColumn.maxWidth = 130
        let mtimeColumn = NSTableColumn(identifier: .init("mtime"))
        mtimeColumn.title = AppSettings.shared.tr("table.modified")
        mtimeColumn.width = 170
        mtimeColumn.minWidth = 150
        outlineView.addTableColumn(nameColumn)
        outlineView.addTableColumn(sizeColumn)
        outlineView.addTableColumn(mtimeColumn)
        outlineView.outlineTableColumn = nameColumn

        let coordinator = context.coordinator
        outlineView.dataSource = coordinator
        outlineView.delegate = coordinator
        outlineView.target = coordinator
        outlineView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))
        outlineView.setDraggingSourceOperationMask(.copy, forLocal: false)
        outlineView.setDraggingSourceOperationMask([], forLocal: true)
        outlineView.onSpace = { [weak coordinator] in
            coordinator?.handlers?.onSpace()
        }
        outlineView.menuProvider = { [weak coordinator] row in
            coordinator?.menu(forRow: row)
        }
        coordinator.outlineView = outlineView

        let scrollView = NSScrollView()
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.handlers = self
        guard let outlineView = scrollView.documentView as? NSOutlineView else { return }
        if coordinator.items != items {
            coordinator.items = items
            outlineView.reloadData()
            coordinator.reapplyExpansion()
        }
        coordinator.reapplySelection()
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.outlineView = nil
    }
}

extension ArchiveOutline {
    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        var handlers: ArchiveOutline?
        var items: [ArchiveItem] = []
        var expanded = Set<String>()
        weak var outlineView: ArchiveOutlineNSView?

        // MARK: - Lookup

        private func path(from item: Any?) -> String? {
            item as? String
        }

        private func find(_ path: String, in nodes: [ArchiveItem]) -> ArchiveItem? {
            for node in nodes {
                if node.path == path { return node }
                if let found = find(path, in: node.children ?? []) { return found }
            }
            return nil
        }

        private func node(for path: String) -> ArchiveItem? {
            find(path, in: items)
        }

        private func children(of path: String?) -> [ArchiveItem] {
            guard let path else { return items }
            return node(for: path)?.children ?? []
        }

        private func parentPath(of path: String, in nodes: [ArchiveItem], parent: String? = nil) -> String? {
            for node in nodes {
                if node.path == path { return parent }
                if let found = parentPath(of: path, in: node.children ?? [], parent: node.path) { return found }
            }
            return nil
        }

        private func depth(of path: String) -> Int {
            var depth = 0
            var current = path
            while let parent = parentPath(of: current, in: items) {
                depth += 1
                current = parent
            }
            return depth
        }

        // MARK: - Reload helpers

        func reapplyExpansion() {
            guard let outlineView else { return }
            for path in expanded.sorted(by: { depth(of: $0) < depth(of: $1) }) {
                outlineView.expandItem(path as NSString)
            }
        }

        func reapplySelection() {
            guard let outlineView, let handlers else { return }
            var current = Set<String>()
            for row in outlineView.selectedRowIndexes {
                if let path = self.path(from: outlineView.item(atRow: row)) { current.insert(path) }
            }
            guard current != handlers.selection else { return }
            var rows = IndexSet()
            for path in handlers.selection {
                let row = outlineView.row(forItem: path as NSString)
                if row >= 0 { rows.insert(row) }
            }
            outlineView.selectRowIndexes(rows, byExtendingSelection: false)
        }

        // MARK: - NSOutlineViewDataSource

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            children(of: path(from: item)).count
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            children(of: path(from: item))[index].path as NSString
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            guard let path = path(from: item), let node = node(for: path) else { return false }
            return node.isDirectory && !(node.children?.isEmpty ?? true)
        }

        func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
            guard let path = path(from: item), let node = node(for: path) else { return nil }
            return handlers?.makePromise(node)
        }

        // MARK: - NSOutlineViewDelegate

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let column = tableColumn?.identifier.rawValue,
                  let path = path(from: item),
                  let node = node(for: path) else { return nil }
            switch column {
            case "name":
                let cell = outlineView.makeView(withIdentifier: .init("NameCell"), owner: nil) as? NSTableCellView ?? Self.makeNameCell()
                if node.isEncrypted, let lock = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: AppSettings.shared.tr("archive.encrypted")) {
                    let attachment = NSTextAttachment()
                    attachment.image = lock
                    let text = NSMutableAttributedString(string: node.name + " ")
                    text.append(NSAttributedString(attachment: attachment))
                    cell.textField?.attributedStringValue = text
                } else {
                    cell.textField?.stringValue = node.name
                }
                cell.imageView?.image = node.icon
                return cell
            case "size":
                return Self.makeTextCell(outlineView, identifier: "SizeCell", text: node.formattedSize, secondary: node.isDirectory)
            default:
                let text = node.mtime?.formatted(date: .abbreviated, time: .shortened) ?? "—"
                return Self.makeTextCell(outlineView, identifier: "TimeCell", text: text, secondary: true)
            }
        }

        private static func makeNameCell() -> NSTableCellView {
            let cell = NSTableCellView()
            cell.identifier = .init("NameCell")
            let imageView = NSImageView()
            imageView.translatesAutoresizingMaskIntoConstraints = false
            let textField = NSTextField(labelWithString: "")
            textField.translatesAutoresizingMaskIntoConstraints = false
            textField.lineBreakMode = .byTruncatingTail
            cell.addSubview(imageView)
            cell.addSubview(textField)
            cell.imageView = imageView
            cell.textField = textField
            NSLayoutConstraint.activate([
                imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                imageView.widthAnchor.constraint(equalToConstant: 16),
                imageView.heightAnchor.constraint(equalToConstant: 16),
                textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 4),
                textField.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -2),
                textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }

        private static func makeTextCell(_ outlineView: NSOutlineView, identifier: String, text: String, secondary: Bool) -> NSTableCellView {
            let cell = outlineView.makeView(withIdentifier: .init(identifier), owner: nil) as? NSTableCellView ?? {
                let cell = NSTableCellView()
                cell.identifier = .init(identifier)
                let textField = NSTextField(labelWithString: "")
                textField.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(textField)
                cell.textField = textField
                NSLayoutConstraint.activate([
                    textField.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                    textField.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -2),
                    textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                ])
                return cell
            }()
            cell.textField?.stringValue = text
            cell.textField?.textColor = secondary ? .secondaryLabelColor : .labelColor
            return cell
        }

        // MARK: - Expansion

        func outlineViewItemDidExpand(_ notification: Notification) {
            guard let path = path(from: notification.userInfo?["NSObject"]) else { return }
            expanded.insert(path)
        }

        func outlineViewItemDidCollapse(_ notification: Notification) {
            guard let path = path(from: notification.userInfo?["NSObject"]) else { return }
            expanded.remove(path)
        }

        @objc func handleDoubleClick(_ sender: NSOutlineView) {
            let row = sender.clickedRow
            guard row >= 0,
                  let item = sender.item(atRow: row),
                  let path = self.path(from: item),
                  let node = node(for: path) else { return }
            if node.isDirectory {
                if sender.isItemExpanded(item) {
                    sender.collapseItem(item)
                } else {
                    sender.expandItem(item)
                }
            } else {
                handlers?.onOpen(path)
            }
        }

        // MARK: - Selection

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard let outlineView, let handlers else { return }
            var newSelection = Set<String>()
            for row in outlineView.selectedRowIndexes {
                if let path = self.path(from: outlineView.item(atRow: row)) { newSelection.insert(path) }
            }
            if newSelection != handlers.selection {
                handlers.selection = newSelection
            }
        }

        // MARK: - Context menu

        func menu(forRow row: Int) -> NSMenu? {
            guard let outlineView, handlers != nil, row >= 0,
                  let path = self.path(from: outlineView.item(atRow: row)),
                  let node = node(for: path) else { return nil }
            if !outlineView.selectedRowIndexes.contains(row) {
                outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
            let menu = NSMenu()
            if !node.isDirectory {
                addItem(to: menu, title: AppSettings.shared.tr("menu.open"), action: #selector(menuOpen(_:)), path: path)
            }
            addItem(to: menu, title: AppSettings.shared.tr("menu.extract_to"), action: #selector(menuExtract(_:)), path: path)
            return menu
        }

        private func addItem(to menu: NSMenu, title: String, action: Selector, path: String) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = path
            menu.addItem(item)
        }

        private func effectivePaths(for path: String) -> [String] {
            guard let handlers else { return [path] }
            if handlers.selection.count > 1 && handlers.selection.contains(path) {
                return Array(handlers.selection)
            }
            return [path]
        }

        @objc private func menuOpen(_ sender: NSMenuItem) {
            guard let path = sender.representedObject as? String else { return }
            handlers?.onOpen(path)
        }

        @objc private func menuExtract(_ sender: NSMenuItem) {
            guard let path = sender.representedObject as? String else { return }
            handlers?.onExtract(effectivePaths(for: path))
        }
    }
}
