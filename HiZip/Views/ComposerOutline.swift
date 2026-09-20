import AppKit
import SwiftUI

final class ComposerOutlineNSView: NSOutlineView {
    var onDeleteKey: (() -> Void)?
    var menuProvider: ((Int) -> NSMenu?)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 {
            onDeleteKey?()
            return
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        return menuProvider?(row(at: point))
    }
}

struct ComposerOutline: NSViewRepresentable {
    struct ExpandRequest: Equatable {
        let target: UUID?
        fileprivate let token = UUID()
    }

    let items: [ComposerNode]
    @Binding var selection: Set<UUID>
    var expandRequest: ExpandRequest?
    var onLoadChildren: (UUID) -> Void
    var onMove: ([UUID], UUID?) -> Void
    var onDropURLs: ([URL], UUID?) -> Void
    var onNewFolder: (UUID?) -> Void
    var onAddFiles: (UUID?) -> Void
    var onRename: (UUID) -> Void
    var onRemove: (UUID) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let outlineView = ComposerOutlineNSView()
        outlineView.headerView = NSTableHeaderView()
        outlineView.usesAutomaticRowHeights = false
        outlineView.rowHeight = 24
        outlineView.indentationPerLevel = 14
        outlineView.allowsMultipleSelection = true
        outlineView.allowsEmptySelection = true
        outlineView.allowsColumnReordering = false

        let nameColumn = NSTableColumn(identifier: .init("name"))
        nameColumn.title = AppSettings.shared.tr("table.name")
        nameColumn.width = 300
        nameColumn.minWidth = 200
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
        outlineView.registerForDraggedTypes([.fileURL, .string, NSPasteboard.PasteboardType("public.plain-text")])
        outlineView.setDraggingSourceOperationMask(.generic, forLocal: true)
        outlineView.setDraggingSourceOperationMask([], forLocal: false)
        outlineView.onDeleteKey = { [weak coordinator] in
            coordinator?.deleteSelected()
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
        if let request = expandRequest, request.token != coordinator.lastExpandToken {
            coordinator.lastExpandToken = request.token
            coordinator.expand(to: request.target)
        }
        coordinator.reapplySelection()
    }

    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.outlineView = nil
    }
}

extension ComposerOutline {
    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate {
        var handlers: ComposerOutline?
        var items: [ComposerNode] = []
        var expanded = Set<UUID>()
        var lastExpandToken: UUID?
        weak var outlineView: ComposerOutlineNSView?

        // MARK: - Lookup

        private func uuid(from item: Any?) -> UUID? {
            (item as? NSString).flatMap { UUID(uuidString: $0 as String) }
        }

        private func findNode(_ id: UUID, in nodes: [ComposerNode]) -> ComposerNode? {
            for node in nodes {
                if node.id == id { return node }
                if let found = findNode(id, in: node.children ?? []) { return found }
            }
            return nil
        }

        private func node(for id: UUID) -> ComposerNode? {
            findNode(id, in: items)
        }

        private func children(of id: UUID?) -> [ComposerNode] {
            guard let id else { return items }
            return node(for: id)?.children ?? []
        }

        private func parentID(of id: UUID, in nodes: [ComposerNode], parent: UUID? = nil) -> UUID? {
            for node in nodes {
                if node.id == id { return parent }
                if let found = parentID(of: id, in: node.children ?? [], parent: node.id) { return found }
            }
            return nil
        }

        private func depth(of id: UUID) -> Int {
            var depth = 0
            var current = id
            while let parent = parentID(of: current, in: items) {
                depth += 1
                current = parent
            }
            return depth
        }

        // MARK: - Reload helpers

        func reapplyExpansion() {
            guard let outlineView else { return }
            for id in expanded.sorted(by: { depth(of: $0) < depth(of: $1) }) {
                outlineView.expandItem(id.uuidString as NSString)
            }
        }

        func expand(to target: UUID?) {
            guard let outlineView, let target else { return }
            var chain: [UUID] = [target]
            var current = target
            while let parent = parentID(of: current, in: items) {
                chain.append(parent)
                current = parent
            }
            for id in chain.reversed() {
                expanded.insert(id)
                outlineView.expandItem(id.uuidString as NSString)
            }
        }

        func reapplySelection() {
            guard let outlineView, let handlers else { return }
            var current = Set<UUID>()
            for row in outlineView.selectedRowIndexes {
                if let id = uuid(from: outlineView.item(atRow: row)) { current.insert(id) }
            }
            guard current != handlers.selection else { return }
            var rows = IndexSet()
            for id in handlers.selection {
                let row = outlineView.row(forItem: id.uuidString as NSString)
                if row >= 0 { rows.insert(row) }
            }
            outlineView.selectRowIndexes(rows, byExtendingSelection: false)
        }

        func deleteSelected() {
            guard let handlers else { return }
            for id in handlers.selection {
                handlers.onRemove(id)
            }
            handlers.selection = []
        }

        // MARK: - NSOutlineViewDataSource

        func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            children(of: uuid(from: item)).count
        }

        func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            children(of: uuid(from: item))[index].id.uuidString as NSString
        }

        func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
            guard let id = uuid(from: item), let node = node(for: id) else { return false }
            return node.acceptsChildren && (node.children == nil || !node.children!.isEmpty)
        }

        func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
            guard let id = uuid(from: item), let handlers else { return nil }
            let ids = handlers.selection.contains(id) && handlers.selection.count > 1
                ? handlers.selection
                : [id]
            return ids.map { $0.uuidString }.joined(separator: "\n") as NSString
        }

        // MARK: - Drop

        private func dropTarget(item: Any?, childIndex: Int) -> UUID? {
            if childIndex == NSOutlineViewDropOnItemIndex {
                guard let id = uuid(from: item), let node = node(for: id) else { return nil }
                return node.acceptsChildren ? id : parentID(of: id, in: items)
            }
            return uuid(from: item)
        }

        func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
            let pasteboard = info.draggingPasteboard
            let hasFiles = pasteboard.types?.contains(.fileURL) == true
            let hasText = pasteboard.availableType(from: [.string, NSPasteboard.PasteboardType("public.plain-text")]) != nil
            guard hasFiles || hasText else { return [] }
            let target = dropTarget(item: item, childIndex: index)
            outlineView.setDropItem(target.map { $0.uuidString as NSString }, dropChildIndex: NSOutlineViewDropOnItemIndex)
            return hasFiles ? .copy : .generic
        }

        func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex: Int) -> Bool {
            guard let handlers else { return false }
            let pasteboard = info.draggingPasteboard
            let target = dropTarget(item: item, childIndex: childIndex)
            if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !urls.isEmpty {
                handlers.onDropURLs(urls, target)
            } else if let string = pasteboard.string(forType: .string) ?? pasteboard.string(forType: NSPasteboard.PasteboardType("public.plain-text")) {
                let ids = string.split(separator: "\n").compactMap { UUID(uuidString: String($0)) }
                guard !ids.isEmpty else { return false }
                handlers.onMove(ids, target)
            } else {
                return false
            }
            if let target {
                expanded.insert(target)
            }
            return true
        }

        // MARK: - NSOutlineViewDelegate

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let column = tableColumn?.identifier.rawValue,
                  let id = uuid(from: item),
                  let node = node(for: id) else { return nil }
            switch column {
            case "name":
                let cell = outlineView.makeView(withIdentifier: .init("NameCell"), owner: nil) as? NSTableCellView ?? Self.makeNameCell()
                cell.textField?.stringValue = node.name
                if node.isFolder {
                    cell.imageView?.image = NSWorkspace.shared.icon(for: .folder)
                } else if let url = node.source {
                    cell.imageView?.image = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
                }
                return cell
            case "size":
                return Self.makeTextCell(outlineView, identifier: "SizeCell", text: sizeText(for: node), secondary: node.acceptsChildren)
            default:
                return Self.makeTextCell(outlineView, identifier: "TimeCell", text: mtimeText(for: node), secondary: true)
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

        private func sizeText(for node: ComposerNode) -> String {
            guard !node.acceptsChildren, let url = node.source,
                  let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return "—" }
            return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        }

        private func mtimeText(for node: ComposerNode) -> String {
            guard !node.acceptsChildren, let url = node.source,
                  let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return "—" }
            return date.formatted(date: .abbreviated, time: .shortened)
        }

        // MARK: - Expansion

        func outlineViewItemWillExpand(_ notification: Notification) {
            guard let id = uuid(from: notification.userInfo?["NSObject"]),
                  let node = node(for: id) else { return }
            if node.sourceIsDirectory && node.children == nil {
                handlers?.onLoadChildren(id)
            }
            expanded.insert(id)
        }

        func outlineViewItemDidCollapse(_ notification: Notification) {
            guard let id = uuid(from: notification.userInfo?["NSObject"]) else { return }
            expanded.remove(id)
        }

        @objc func handleDoubleClick(_ sender: NSOutlineView) {
            let row = sender.clickedRow
            guard row >= 0,
                  let item = sender.item(atRow: row),
                  let id = uuid(from: item),
                  node(for: id)?.acceptsChildren == true else { return }
            if sender.isItemExpanded(item) {
                sender.collapseItem(item)
            } else {
                sender.expandItem(item)
            }
        }

        // MARK: - Selection

        func outlineViewSelectionDidChange(_ notification: Notification) {
            guard let outlineView, let handlers else { return }
            var newSelection = Set<UUID>()
            for row in outlineView.selectedRowIndexes {
                if let id = uuid(from: outlineView.item(atRow: row)) { newSelection.insert(id) }
            }
            if newSelection != handlers.selection {
                handlers.selection = newSelection
            }
        }

        // MARK: - Context menu

        func menu(forRow row: Int) -> NSMenu? {
            guard let outlineView, row >= 0,
                  let id = uuid(from: outlineView.item(atRow: row)),
                  let node = node(for: id) else { return nil }
            if !outlineView.selectedRowIndexes.contains(row) {
                outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
            let menu = NSMenu()
            if node.acceptsChildren {
                addItem(to: menu, title: AppSettings.shared.tr("menu.new_folder_here"), action: #selector(menuNewFolder(_:)), id: id)
                addItem(to: menu, title: AppSettings.shared.tr("menu.add_files_here"), action: #selector(menuAddFiles(_:)), id: id)
                menu.addItem(.separator())
            }
            addItem(to: menu, title: AppSettings.shared.tr("menu.rename"), action: #selector(menuRename(_:)), id: id)
            addItem(to: menu, title: AppSettings.shared.tr("menu.remove_from_archive"), action: #selector(menuRemove(_:)), id: id)
            return menu
        }

        private func addItem(to menu: NSMenu, title: String, action: Selector, id: UUID) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = id
            menu.addItem(item)
        }

        @objc private func menuNewFolder(_ sender: NSMenuItem) {
            guard let id = sender.representedObject as? UUID else { return }
            expanded.insert(id)
            handlers?.onNewFolder(id)
        }

        @objc private func menuAddFiles(_ sender: NSMenuItem) {
            guard let id = sender.representedObject as? UUID else { return }
            expanded.insert(id)
            handlers?.onAddFiles(id)
        }

        @objc private func menuRename(_ sender: NSMenuItem) {
            guard let id = sender.representedObject as? UUID else { return }
            handlers?.onRename(id)
        }

        @objc private func menuRemove(_ sender: NSMenuItem) {
            guard let id = sender.representedObject as? UUID else { return }
            handlers?.onRemove(id)
        }
    }
}
