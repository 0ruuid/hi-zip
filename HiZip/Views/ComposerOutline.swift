import AppKit
import SwiftUI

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
    var onSpace: () -> Bool
    var onRename: (UUID) -> Void
    var onRemove: (UUID) -> Void
    var makePromise: (UUID) -> NSFilePromiseProvider?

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
        outlineView.registerForDraggedTypes([.fileURL, ArchiveDragPromise.internalType])
        outlineView.setDraggingSourceOperationMask(.move, forLocal: true)
        outlineView.setDraggingSourceOperationMask(.copy, forLocal: false)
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
        private let dragMarker = UUID().uuidString
        private var draggedIDs: [UUID] = []
        var items: [ComposerNode] = []
        var expanded = Set<UUID>()
        var lastExpandToken: UUID?
        weak var outlineView: WorkspaceOutlineView?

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

        func renameSelected() -> Bool {
            guard let handlers, handlers.selection.count == 1, let id = handlers.selection.first else { return false }
            handlers.onRename(id)
            return true
        }

        func deleteSelected() -> Bool {
            guard let handlers, !handlers.selection.isEmpty else { return false }
            remove(Array(handlers.selection))
            return true
        }

        private func remove(_ ids: [UUID]) {
            guard let handlers else { return }
            for id in ids { handlers.onRemove(id) }
            handlers.selection.subtract(ids)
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
            guard let id = uuid(from: item), let handlers, let promise = handlers.makePromise(id) else { return nil }
            (promise as? ArchiveDragPromise)?.internalMarker = dragMarker
            return promise
        }

        func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, willBeginAt screenPoint: NSPoint, forItems items: [Any]) {
            draggedIDs = items.compactMap { uuid(from: $0) }
        }

        func outlineView(_ outlineView: NSOutlineView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            draggedIDs = []
        }

        private func isInternalDrag(_ info: NSDraggingInfo, in outlineView: NSOutlineView) -> Bool {
            (info.draggingSource as? NSOutlineView) === outlineView
                || (!draggedIDs.isEmpty && info.draggingPasteboard.string(forType: ArchiveDragPromise.internalType) == dragMarker)
        }

        private func dropTarget(item: Any?, childIndex: Int) -> UUID? {
            guard let id = uuid(from: item) else { return nil }
            if childIndex != NSOutlineViewDropOnItemIndex || node(for: id)?.acceptsChildren == true { return id }
            return parentID(of: id, in: items)
        }

        func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo, proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
            let target = dropTarget(item: item, childIndex: index)
            let local = isInternalDrag(info, in: outlineView)
            if let target, node(for: target)?.acceptsChildren != true { return [] }
            if local {
                guard !draggedIDs.isEmpty, !draggedIDs.contains(where: { id in
                    guard var parent = target else { return false }
                    while true {
                        if parent == id { return true }
                        guard let next = parentID(of: parent, in: items) else { return false }
                        parent = next
                    }
                }), draggedIDs.contains(where: { parentID(of: $0, in: items) != target }) else { return [] }
            } else {
                guard info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else { return [] }
            }
            outlineView.setDropItem(target.map { $0.uuidString as NSString }, dropChildIndex: NSOutlineViewDropOnItemIndex)
            return local ? .move : .copy
        }

        func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo, item: Any?, childIndex: Int) -> Bool {
            guard let handlers else { return false }
            let target = dropTarget(item: item, childIndex: childIndex)
            if isInternalDrag(info, in: outlineView) {
                let ids = draggedIDs.filter { id in
                    var parent = parentID(of: id, in: items)
                    while let current = parent {
                        if draggedIDs.contains(current) { return false }
                        parent = parentID(of: current, in: items)
                    }
                    return true
                }
                guard !ids.isEmpty else { return false }
                handlers.onMove(ids, target)
            } else {
                guard let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
                      !urls.isEmpty else { return false }
                handlers.onDropURLs(urls, target)
            }
            expand(to: target)
            return true
        }

        // MARK: - NSOutlineViewDelegate

        func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
            workspaceOutlineRow(in: outlineView)
        }

        func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
            guard let column = tableColumn?.identifier.rawValue,
                  let id = uuid(from: item),
                  let node = node(for: id) else { return nil }
            switch column {
            case "name":
                let cell = outlineView.makeView(withIdentifier: .init("NameCell"), owner: nil) as? NSTableCellView ?? Self.makeNameCell()
                cell.textField?.stringValue = node.name
                cell.toolTip = node.name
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
            textField.lineBreakMode = .byTruncatingMiddle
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
                textField.lineBreakMode = .byClipping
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
            guard row >= 0, let item = sender.item(atRow: row),
                  let id = uuid(from: item), let node = node(for: id) else { return }
            if node.acceptsChildren {
                if sender.isItemExpanded(item) { sender.collapseItem(item) } else { sender.expandItem(item) }
            } else {
                _ = handlers?.onSpace()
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
            guard let outlineView, let handlers else { return nil }
            let id = row >= 0 ? uuid(from: outlineView.item(atRow: row)) : nil
            var selected: [UUID] = []
            var folder: UUID?
            if let id, let node = node(for: id) {
                if !outlineView.selectedRowIndexes.contains(row) {
                    outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                }
                selected = outlineView.selectedRowIndexes.compactMap { uuid(from: outlineView.item(atRow: $0)) }
                folder = node.acceptsChildren ? id : parentID(of: id, in: items)
            }
            let menu = NSMenu()
            addWorkspaceEditItems(to: menu, newFolder: {
                handlers.onNewFolder(folder)
            }, add: {
                handlers.onAddFiles(folder)
            }, rename: selected.count == 1 ? { handlers.onRename(selected[0]) } : nil,
               delete: selected.isEmpty ? nil : { [weak self] in self?.remove(selected) })
            return menu
        }
    }
}
