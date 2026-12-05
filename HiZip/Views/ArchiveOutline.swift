import AppKit
import SwiftUI

final class ArchiveDragPromise: NSFilePromiseProvider {
    static let internalType = NSPasteboard.PasteboardType("com.hiusers.hizip.archive-items")
    var internalMarker: String?

    override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        super.writableTypes(for: pasteboard) + (internalMarker == nil ? [] : [Self.internalType])
    }

    override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        type == Self.internalType ? internalMarker : super.pasteboardPropertyList(forType: type)
    }
}

private final class ArchiveRowView: NSTableRowView {
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }

    override func drawSelection(in dirtyRect: NSRect) {
        let focused = isEmphasized && window?.isKeyWindow == true
        NSColor.labelColor.withAlphaComponent(focused ? 0.14 : 0.08).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0, dy: 1), xRadius: 5, yRadius: 5).fill()
    }
}

@MainActor
func configureWorkspaceOutline(_ outlineView: NSOutlineView) {
    outlineView.headerView = NSTableHeaderView()
    outlineView.style = .inset
    outlineView.rowHeight = 24
    outlineView.intercellSpacing.height = 0
    outlineView.backgroundColor = .clear
    outlineView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
    outlineView.indentationPerLevel = 14
    outlineView.allowsMultipleSelection = true
    outlineView.allowsEmptySelection = true
    outlineView.allowsColumnReordering = false

    let nameColumn = NSTableColumn(identifier: .init("name"))
    nameColumn.title = AppSettings.shared.tr("table.name")
    nameColumn.width = 320
    nameColumn.minWidth = 214
    let sizeColumn = NSTableColumn(identifier: .init("size"))
    sizeColumn.title = AppSettings.shared.tr("table.size")
    sizeColumn.width = 80
    sizeColumn.minWidth = 70
    sizeColumn.maxWidth = 130
    sizeColumn.resizingMask = .userResizingMask
    let mtimeColumn = NSTableColumn(identifier: .init("mtime"))
    mtimeColumn.title = AppSettings.shared.tr("table.modified")
    mtimeColumn.width = 160
    mtimeColumn.minWidth = 150
    mtimeColumn.resizingMask = .userResizingMask
    outlineView.addTableColumn(nameColumn)
    outlineView.addTableColumn(sizeColumn)
    outlineView.addTableColumn(mtimeColumn)
    outlineView.outlineTableColumn = nameColumn
}

private final class WorkspaceOutlineScrollView: NSScrollView {
    override func menu(for event: NSEvent) -> NSMenu? {
        (documentView as? WorkspaceOutlineView)?.menuProvider?(-1) ?? super.menu(for: event)
    }
}

@MainActor
func workspaceOutlineScrollView(_ outlineView: NSOutlineView) -> NSScrollView {
    let scrollView = WorkspaceOutlineScrollView()
    scrollView.documentView = outlineView
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.drawsBackground = false
    return scrollView
}

@MainActor
func workspaceOutlineRow(in outlineView: NSOutlineView) -> NSTableRowView {
    let identifier = NSUserInterfaceItemIdentifier("ArchiveRow")
    if let row = outlineView.makeView(withIdentifier: identifier, owner: nil) as? NSTableRowView { return row }
    let row = ArchiveRowView()
    row.identifier = identifier
    return row
}

struct ArchiveOutline: NSViewRepresentable {
    let items: [ArchiveItem]
    @Binding var selection: Set<String>
    var onOpen: (String) -> Void
    var onExtract: ([String]) -> Void
    var onSpace: () -> Bool
    var onNewFolder: (String?) -> Bool
    let editable: Bool
    var onEdit: (ArchiveEdit) -> Void
    var onRename: (String) -> Void
    var onDelete: ([String]) -> Void
    var makePromise: (ArchiveItem) -> NSFilePromiseProvider?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let outlineView = WorkspaceOutlineView()
        configureWorkspaceOutline(outlineView)

        let coordinator = context.coordinator
        outlineView.dataSource = coordinator
        outlineView.delegate = coordinator
        outlineView.target = coordinator
        outlineView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))
        outlineView.setDraggingSourceOperationMask(.copy, forLocal: false)
        outlineView.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        outlineView.registerForDraggedTypes([.fileURL, ArchiveDragPromise.internalType])
        outlineView.onSpace = { [weak coordinator] in coordinator?.handlers?.onSpace() ?? false }
        outlineView.onRename = { [weak coordinator] in coordinator?.renameSelected() ?? false }
        outlineView.onDelete = { [weak coordinator] in coordinator?.deleteSelected() ?? false }
        outlineView.menuProvider = { [weak coordinator] row in
            coordinator?.menu(forRow: row)
        }
        coordinator.outlineView = outlineView

        return workspaceOutlineScrollView(outlineView)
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
        private let dragMarker = UUID().uuidString
        private var draggedPaths: [String] = []
        var items: [ArchiveItem] = []
        var expanded = Set<String>()
        weak var outlineView: WorkspaceOutlineView?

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
            return node.isFolder && !(node.children?.isEmpty ?? true)
        }

        func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
            guard let path = path(from: item), let node = node(for: path) else { return nil }
            let promise = handlers?.makePromise(node)
            (promise as? ArchiveDragPromise)?.internalMarker = dragMarker
            return promise
        }

        // MARK: - Drag within or into the archive

        func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forItems items: [Any]) {
            draggedPaths = items.compactMap { path(from: $0) }
        }

        func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            draggedPaths = []
        }

        private func isInternalDrag(_ info: NSDraggingInfo, in outlineView: NSOutlineView) -> Bool {
            (info.draggingSource as? NSOutlineView) === outlineView
                || (!draggedPaths.isEmpty && info.draggingPasteboard.string(forType: ArchiveDragPromise.internalType) == dragMarker)
        }

        private func targetFolder(_ item: Any?, index: Int) -> String? {
            guard let path = path(from: item) else { return nil }
            if index != NSOutlineViewDropOnItemIndex || node(for: path)?.isFolder == true { return path }
            let parent = parentPath(of: path, in: items)
            return parent
        }

        func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
            guard handlers?.editable == true else { return [] }
            let folder = targetFolder(item, index: index)
            let local = isInternalDrag(info, in: outlineView)
            if let folder, node(for: folder)?.isFolder != true { return [] }
            if local {
                guard !draggedPaths.isEmpty,
                      !draggedPaths.contains(where: { path in folder.map { ArchivePath.isSameOrDescendant($0, of: path) } ?? false }),
                      draggedPaths.contains(where: { ArchiveEditPlan.parent(of: $0) != (folder ?? "") }) else { return [] }
            } else {
                guard info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else { return [] }
            }
            outlineView.setDropItem(folder.map { $0 as NSString }, dropChildIndex: NSOutlineViewDropOnItemIndex)
            return local ? .move : .copy
        }

        func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex: Int) -> Bool {
            guard let handlers, handlers.editable else { return false }
            let target = targetFolder(item, index: childIndex)
            if let target, node(for: target)?.isFolder != true { return false }
            if isInternalDrag(info, in: outlineView) {
                guard !draggedPaths.isEmpty else { return false }
                handlers.onEdit(.move(draggedPaths, into: target))
            } else {
                guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
                      !urls.isEmpty else { return false }
                handlers.onEdit(.add(urls, into: target))
            }
            if let target {
                expanded.insert(target)
                outlineView.expandItem(target as NSString)
            }
            return true
        }

        // MARK: - NSOutlineViewDelegate

        func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
            workspaceOutlineRow(in: outlineView)
        }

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
                cell.toolTip = node.name
                cell.imageView?.image = node.icon
                return cell
            case "size":
                return Self.makeTextCell(outlineView, identifier: "SizeCell", text: node.formattedSize, secondary: node.isFolder)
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
                textField.lineBreakMode = .byTruncatingTail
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
            cell.toolTip = text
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
            if node.isFolder {
                if sender.isItemExpanded(item) {
                    sender.collapseItem(item)
                } else {
                    sender.expandItem(item)
                }
            } else if node.packageType != nil {
                _ = handlers?.onSpace()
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
            guard let outlineView, let handlers else { return nil }
            let menu = NSMenu()
            let path = row >= 0 ? self.path(from: outlineView.item(atRow: row)) : nil
            var selected: [String] = []
            var folder: String?
            if let path, let node = node(for: path) {
                if !outlineView.selectedRowIndexes.contains(row) {
                    outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                }
                selected = outlineView.selectedRowIndexes.compactMap { self.path(from: outlineView.item(atRow: $0)) }
                folder = node.isFolder ? path : ArchivePath.parent(of: path)
                if !node.isFolder && node.packageType == nil {
                    addItem(to: menu, title: AppSettings.shared.tr("menu.open"), action: #selector(menuOpen(_:)), path: path)
                }
                addItem(to: menu, title: AppSettings.shared.tr("menu.extract_to"), action: #selector(menuExtract(_:)), path: path)
            }
            if handlers.editable {
                addWorkspaceEditItems(to: menu, newFolder: { [weak self] in
                    if handlers.onNewFolder(folder) { self?.expandFolder(folder) }
                }, add: { [weak self] in
                    ArchiveEditPanels.add { urls in
                        self?.expandFolder(folder)
                        handlers.onEdit(.add(urls, into: folder))
                    }
                }, rename: selected.count == 1 ? { handlers.onRename(selected[0]) } : nil,
                   delete: selected.isEmpty ? nil : { handlers.onDelete(selected) })
            }
            return menu.items.isEmpty ? nil : menu
        }

        private func expandFolder(_ folder: String?) {
            guard let folder else { return }
            expanded.insert(folder)
            outlineView?.expandItem(folder as NSString)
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

        func renameSelected() -> Bool {
            guard let handlers, handlers.editable, handlers.selection.count == 1,
                  let path = handlers.selection.first else { return false }
            handlers.onRename(path)
            return true
        }

        func deleteSelected() -> Bool {
            guard let handlers, handlers.editable, !handlers.selection.isEmpty else { return false }
            handlers.onDelete(Array(handlers.selection))
            return true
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
