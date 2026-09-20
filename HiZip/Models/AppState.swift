import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ArchiveDocument {
    let url: URL
    let items: [ArchiveItem]
    let allItems: [ArchiveItem]
    let fileCount: Int
    let totalSize: Int64
}

struct ExtractionTask: Identifiable {
    enum Status {
        case running
        case done(Int)
        case failed(String)
    }
    let id = UUID()
    let name: String
    let destination: URL
    var status: Status
    var progress: Progress?
}

struct ComposerNode: Identifiable, Hashable {
    let id = UUID()
    var name: String
    var source: URL?
    var sourceIsDirectory: Bool
    var children: [ComposerNode]?

    var isFolder: Bool { source == nil }
    var acceptsChildren: Bool { isFolder || sourceIsDirectory }

    init(name: String, source: URL) {
        self.name = name
        self.source = source
        self.sourceIsDirectory = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }

    init(folder name: String) {
        self.name = name
        self.sourceIsDirectory = false
        self.children = []
    }
}

struct ComposerState {
    var destination: URL
    var password: String?
    var items: [ComposerNode] = []
}

@Observable
final class AppState {
    var showImporter = false
    var document: ArchiveDocument?
    var composer: ComposerState?
    var isLoading = false
    var errorMessage: String?
    var tasks: [ExtractionTask] = []
    var selection = Set<String>()
    var previewURL: URL?
    var isPreparingPreview = false

    private let archiveService = ArchiveService()
    private var activeScopedURL: URL?
    private var previewTempDir: URL?
    private var itemKinds: [String: Bool] = [:]
    private var itemSizes: [String: Int64] = [:]
    private var archivePassword: String?
    private var composerAccessedURLs = Set<URL>()
    private var pendingExtractAfterOpen = false

    // MARK: - Quick actions (Finder extension)

    @MainActor
    func handleActionURL(_ url: URL) {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let urls = (components.queryItems ?? [])
            .filter { $0.name == "path" }
            .compactMap(\.value)
            .map { URL(fileURLWithPath: $0) }
        NSApp.activate(ignoringOtherApps: true)
        switch components.host {
        case "compress":
            newArchive(with: urls)
        case "extract":
            guard let target = urls.first else { return }
            quickActionExtract(target)
        default:
            break
        }
    }

    @MainActor
    func quickActionExtract(_ url: URL) {
        quickActionExtract([url])
    }

    @MainActor
    func quickActionExtract(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task { @MainActor in
            for url in urls {
                pendingExtractAfterOpen = true
                await load(url: url)
            }
        }
    }

    private func isJunkPath(_ path: String) -> Bool {
        guard !AppSettings.shared.keepArchiveJunk else { return false }
        return ArchivePath.isJunk(path)
    }

    private func normalizedSelectionPaths(_ paths: [String]?) -> [String]? {
        ArchivePath.normalizedSelection(paths, skipJunkFiles: !AppSettings.shared.keepArchiveJunk)
    }

    private func extractionRootNames(paths: [String]?) -> Set<String> {
        guard let doc = document else { return [] }
        if let paths {
            return Set(normalizedSelectionPaths(paths)?.compactMap { path in
                return path.split(separator: "/", omittingEmptySubsequences: true).first.map(String.init)
            } ?? [])
        }
        return Set(doc.allItems
            .filter { !$0.path.contains("/") && !isJunkPath($0.path) }
            .map(\.name))
    }

    private func extractionSelectionCount(paths: [String]?) -> Int {
        guard let paths else { return extractionRootNames(paths: nil).count }
        return normalizedSelectionPaths(paths)?.count ?? 0
    }

    private func archiveBaseName() -> String {
        guard let url = document?.url else { return "Archive" }
        let fileName = url.lastPathComponent
        let name: String
        if let format = AppSettings.ArchiveFormatPreference.matching(url: url) {
            let suffix = ".\(format.rawValue)"
            name = fileName.lowercased().hasSuffix(suffix)
                ? String(fileName.dropLast(suffix.count))
                : url.deletingPathExtension().lastPathComponent
        } else {
            name = url.deletingPathExtension().lastPathComponent
        }
        return name.isEmpty ? "Archive" : name
    }

    @MainActor
    private func extractionDestination(in base: URL, paths: [String]?) -> URL {
        guard extractionSelectionCount(paths: paths) > 1 else { return base }
        let baseName = archiveBaseName()
        var dest = base.appendingPathComponent(baseName, isDirectory: true)
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path(percentEncoded: false)) {
            dest = base.appendingPathComponent("\(baseName) \(n)", isDirectory: true)
            n += 1
        }
        return dest
    }

    @MainActor
    private func applicationConflicts(paths: [String]?, destination: URL) -> [String] {
        guard let doc = document else { return [] }
        let selectedItems: [ArchiveItem]
        if let paths {
            let items = Dictionary(uniqueKeysWithValues: doc.allItems.map { ($0.path, $0) })
            selectedItems = normalizedSelectionPaths(paths)?.compactMap { items[$0] } ?? []
        } else {
            selectedItems = doc.allItems.filter { !$0.path.contains("/") }
        }
        let fm = FileManager.default
        return selectedItems
            .filter { $0.isDirectory && $0.name.lowercased().hasSuffix(".app") }
            .filter {
                fm.fileExists(atPath: destination.appendingPathComponent($0.name, isDirectory: true).path(percentEncoded: false))
            }
            .map(\.name)
    }

    @MainActor
    private func confirmReplacingApplications(_ names: [String]) -> Set<String>? {
        guard !names.isEmpty else { return [] }
        let alert = NSAlert()
        alert.messageText = AppSettings.shared.tr("extract.replace_title")
        alert.informativeText = AppSettings.shared.tr("extract.replace_message", names.joined(separator: ", "))
        alert.addButton(withTitle: AppSettings.shared.tr("extract.replace_button"))
        alert.addButton(withTitle: AppSettings.shared.tr("common.cancel"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn ? Set(names) : nil
    }

    @MainActor
    func quickActionCompress(_ urls: [URL]) {
        guard let first = urls.first else { return }
        let settings = AppSettings.shared
        let directory = first.deletingLastPathComponent()
        guard let accessURL = FolderAccess.requestWriteAccess(to: directory) else {
            HiZipLogger.quickAction.notice("operation=compress status=cancelled reason=no-write-access")
            return
        }
        HiZipLogger.quickAction.notice("operation=compress status=access-granted")
        let baseName = urls.count == 1
            ? first.deletingPathExtension().lastPathComponent
            : directory.lastPathComponent
        let ext = settings.defaultFormat.rawValue
        var dest = directory.appendingPathComponent("\(baseName).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path(percentEncoded: false)) {
            dest = directory.appendingPathComponent("\(baseName) \(n).\(ext)")
            n += 1
        }
        let sources = urls.map { ArchiveSource(name: $0.lastPathComponent, url: $0) }
        NotificationManager.shared.requestAuthorizationIfNeeded()
        let progress = Progress(totalUnitCount: max(urls.reduce(Int64(0)) { total, url in
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            return total + (isDirectory ? diskSize(of: url) : Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
        }, 1))
        let task = ExtractionTask(name: dest.lastPathComponent, destination: dest, status: .running, progress: progress)
        tasks.insert(task, at: 0)
        Task {
            let scoped = accessURL.startAccessingSecurityScopedResource()
            defer { if scoped { accessURL.stopAccessingSecurityScopedResource() } }
            HiZipLogger.quickAction.notice("operation=compress status=started scoped=\(scoped, privacy: .public)")
            let accessing = urls.map { ($0, $0.startAccessingSecurityScopedResource()) }
            defer { for (url, did) in accessing where did { url.stopAccessingSecurityScopedResource() } }
            do {
                let count = try await archiveService.createArchive(from: sources, to: dest, progress: progress, compressionLevel: settings.compressionLevel.value, filter: settings.compressionFilter)
                HiZipLogger.quickAction.notice("operation=compress status=success entries=\(count, privacy: .public)")
                updateTask(task.id, status: .done(count))
                guard settings.notifyOnCompletion else { return }
                NotificationManager.shared.post(
                    id: task.id.uuidString,
                    title: settings.tr("notify.compress_done"),
                    body: settings.tr("notify.compress_done_body", Int64(count), dest.lastPathComponent),
                    destination: dest
                )
            } catch {
                HiZipLogger.failure(error, operation: "compress")
                updateTask(task.id, status: .failed(error.localizedDescription))
                guard settings.notifyOnCompletion else { return }
                NotificationManager.shared.post(
                    id: task.id.uuidString,
                    title: settings.tr("notify.compress_failed"),
                    body: "\(dest.lastPathComponent) · \(error.localizedDescription)",
                    destination: dest
                )
            }
        }
    }

    @MainActor
    func open(url: URL) {
        Task { @MainActor in
            await load(url: url)
        }
    }

    @MainActor
    private func load(url: URL) async {
        isLoading = true
        errorMessage = nil
        archivePassword = nil
        composer = nil
        let accessing = url.startAccessingSecurityScopedResource()
        do {
            let allEntries = try await withPassword(archiveName: url.lastPathComponent) { password in
                try await archiveService.listContents(of: url, password: password, includeHidden: true)
            }
            let visibleEntries = AppSettings.shared.showHiddenFiles
                ? allEntries
                : allEntries.filter { !$0.path.split(separator: "/").contains { $0.hasPrefix(".") } }
            let tree = ArchiveItem.buildTree(from: visibleEntries)
            let allTree = ArchiveItem.buildTree(from: allEntries)
            let files = visibleEntries.filter { !$0.isDirectory }
            document = ArchiveDocument(
                url: url,
                items: tree,
                allItems: allTree,
                fileCount: files.count,
                totalSize: files.reduce(0) { $0 + $1.size }
            )
            if accessing {
                if let old = activeScopedURL, old != url {
                    old.stopAccessingSecurityScopedResource()
                }
                activeScopedURL = url
            }
            selection = []
            previewURL = nil
            cleanupPreviewTempDir()
            itemKinds = Dictionary(visibleEntries.map { ($0.path, $0.isDirectory) }, uniquingKeysWith: { first, _ in first })
            itemSizes = Dictionary(visibleEntries.map { ($0.path, $0.size) }, uniquingKeysWith: { first, _ in first })
            if pendingExtractAfterOpen {
                pendingExtractAfterOpen = false
                if let accessURL = FolderAccess.requestWriteAccess(to: url.deletingLastPathComponent()),
                   let extractionTask = extract(to: url.deletingLastPathComponent(), accessURL: accessURL) {
                    await extractionTask.value
                }
            }
        } catch {
            HiZipLogger.failure(error, operation: "load")
            if accessing { url.stopAccessingSecurityScopedResource() }
            pendingExtractAfterOpen = false
            if let e = error as? HiZipError, case .cancelled = e {
            } else {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }

    @MainActor
    func refreshDocument() {
        guard let url = document?.url else { return }
        open(url: url)
    }

    // MARK: - Create archive

    @MainActor
    func newArchive() {
        let settings = AppSettings.shared
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(settings.tr("app.untitled")).\(settings.defaultFormat.rawValue)"
        panel.allowedContentTypes = [settings.defaultFormat.utType] + AppSettings.ArchiveFormatPreference.allCases
            .filter { $0 != settings.defaultFormat }
            .map(\.utType)
        panel.message = settings.tr("app.save_panel_message")
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        previewURL = nil
        cleanupPreviewTempDir()
        composer = ComposerState(destination: dest)
    }

    @MainActor
    func newArchive(with urls: [URL]) {
        guard !urls.isEmpty else { return }
        newArchive()
        guard composer != nil else { return }
        addToComposer(urls)
    }

    @MainActor
    func setComposerPassword(_ password: String?) {
        guard composer != nil else { return }
        composer!.password = password?.isEmpty == false ? password : nil
    }

    @MainActor
    func setComposerFormat(_ format: AppSettings.ArchiveFormatPreference) {
        guard let composer else { return }
        let dest = composer.destination
        var base = dest.lastPathComponent
        for known in AppSettings.ArchiveFormatPreference.allCases.sorted(by: { $0.rawValue.count > $1.rawValue.count })
        where base.lowercased().hasSuffix("." + known.rawValue) {
            base = String(base.dropLast(known.rawValue.count + 1))
            break
        }
        if base.isEmpty { base = AppSettings.shared.tr("app.untitled") }
        self.composer!.destination = dest.deletingLastPathComponent()
            .appendingPathComponent("\(base).\(format.rawValue)")
        if !format.supportsEncryption {
            self.composer!.password = nil
        }
    }

    @MainActor
    func addToComposer(_ urls: [URL], into folderID: UUID? = nil) {
        guard composer != nil else { return }
        for url in urls where !composerContainsSource(url) && !composerContainsName(url.lastPathComponent, into: folderID) {
            insertComposerNode(ComposerNode(name: url.lastPathComponent, source: url), into: folderID)
            if !composerAccessedURLs.contains(url), url.startAccessingSecurityScopedResource() {
                composerAccessedURLs.insert(url)
            }
        }
    }

    @MainActor
    func composerNewFolder(into folderID: UUID? = nil) {
        guard composer != nil else { return }
        var name = AppSettings.shared.tr("folder.default_name")
        var n = 2
        while composerContainsName(name, into: folderID) {
            name = AppSettings.shared.tr("folder.default_name_n", Int64(n))
            n += 1
        }
        insertComposerNode(ComposerNode(folder: name), into: folderID)
    }

    @MainActor
    func loadComposerChildren(_ id: UUID) {
        guard let composer,
              let node = findNode(id, in: composer.items),
              node.sourceIsDirectory, node.children == nil,
              let url = node.source else { return }
        var children: [ComposerNode] = []
        if let urls = try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        ) {
            children = urls.map { ComposerNode(name: $0.lastPathComponent, source: $0) }
        }
        children.sort { lhs, rhs in
            if lhs.sourceIsDirectory != rhs.sourceIsDirectory { return lhs.sourceIsDirectory }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        _ = updateNode(id, in: &self.composer!.items) { $0.children = children }
    }

    @MainActor
    func removeComposerNode(_ id: UUID) {
        guard composer != nil else { return }
        if let node = removeNode(id, from: &composer!.items) {
            for url in composerSourceURLs([node]) {
                if composerAccessedURLs.remove(url) != nil {
                    url.stopAccessingSecurityScopedResource()
                }
            }
        }
    }

    @MainActor
    func renameComposerNode(_ id: UUID, to name: String) {
        guard composer != nil, !name.isEmpty else { return }
        updateNode(id, in: &composer!.items) { $0.name = name }
    }

    @MainActor
    func moveComposerNode(_ id: UUID, into folderID: UUID?) {
        guard composer != nil, id != folderID else { return }
        if let folderID, isDescendant(folderID, of: id) { return }
        guard let node = findNode(id, in: composer!.items) else { return }
        if composerContainsName(node.name, into: folderID) { return }
        guard let removed = removeNode(id, from: &composer!.items) else { return }
        insertComposerNode(removed, into: folderID)
    }

    // MARK: Composer tree helpers

    @MainActor
    private func insertComposerNode(_ node: ComposerNode, into folderID: UUID?) {
        guard composer != nil else { return }
        if let folderID {
            if let target = findNode(folderID, in: composer!.items),
               target.sourceIsDirectory, target.children == nil {
                loadComposerChildren(folderID)
            }
            _ = updateNode(folderID, in: &composer!.items) { node0 in
                if node0.children == nil { node0.children = [] }
                node0.children?.append(node)
            }
        } else {
            composer!.items.append(node)
        }
    }

    private func composerContainsSource(_ url: URL) -> Bool {
        let target = url.standardizedFileURL.path(percentEncoded: false)
        func walk(_ nodes: [ComposerNode]) -> Bool {
            for node in nodes {
                if let source = node.source {
                    let sourcePath = source.standardizedFileURL.path(percentEncoded: false)
                    if sourcePath == target { return true }
                    if node.sourceIsDirectory && node.children == nil,
                       target.hasPrefix(sourcePath + "/") { return true }
                }
                if walk(node.children ?? []) { return true }
            }
            return false
        }
        return walk(composer?.items ?? [])
    }

    private func composerContainsName(_ name: String, into folderID: UUID?) -> Bool {
        guard let composer else { return false }
        let siblings: [ComposerNode]
        if let folderID {
            siblings = findNode(folderID, in: composer.items)?.children ?? []
        } else {
            siblings = composer.items
        }
        return siblings.contains { $0.name == name }
    }

    private func findNode(_ id: UUID, in nodes: [ComposerNode]) -> ComposerNode? {
        for node in nodes {
            if node.id == id { return node }
            if let found = findNode(id, in: node.children ?? []) { return found }
        }
        return nil
    }

    @discardableResult
    private func updateNode(_ id: UUID, in nodes: inout [ComposerNode], _ body: (inout ComposerNode) -> Void) -> Bool {
        for i in nodes.indices {
            if nodes[i].id == id {
                body(&nodes[i])
                return true
            }
            if nodes[i].children != nil, updateNode(id, in: &nodes[i].children!, body) {
                return true
            }
        }
        return false
    }

    private func removeNode(_ id: UUID, from nodes: inout [ComposerNode]) -> ComposerNode? {
        if let index = nodes.firstIndex(where: { $0.id == id }) {
            return nodes.remove(at: index)
        }
        for i in nodes.indices where nodes[i].children != nil {
            if let found = removeNode(id, from: &nodes[i].children!) {
                return found
            }
        }
        return nil
    }

    private func isDescendant(_ id: UUID, of ancestorID: UUID) -> Bool {
        func contains(_ target: UUID, in nodes: [ComposerNode]) -> Bool {
            nodes.contains { $0.id == target || contains(target, in: $0.children ?? []) }
        }
        guard let ancestor = findNode(ancestorID, in: composer?.items ?? []) else { return false }
        return contains(id, in: ancestor.children ?? [])
    }

    private func composerSourceURLs(_ nodes: [ComposerNode]) -> [URL] {
        nodes.flatMap { node in
            if let url = node.source { return [url] }
            return composerSourceURLs(node.children ?? [])
        }
    }

    private func archiveSources(from nodes: [ComposerNode]) -> [ArchiveSource] {
        nodes.map { node in
            if let url = node.source {
                return ArchiveSource(name: node.name, url: url, children: node.children.map { archiveSources(from: $0) })
            }
            return ArchiveSource(directory: node.name, children: archiveSources(from: node.children ?? []))
        }
    }

    @MainActor
    func cancelComposer() {
        releaseComposerAccess()
        previewURL = nil
        cleanupPreviewTempDir()
        composer = nil
    }

    private func releaseComposerAccess() {
        for url in composerAccessedURLs {
            url.stopAccessingSecurityScopedResource()
        }
        composerAccessedURLs = []
    }

    @MainActor
    func compressComposer() {
        guard let composer, !composer.items.isEmpty else { return }
        let dest = composer.destination
        let password = composer.password
        let sources = archiveSources(from: composer.items)
        let urls = composerSourceURLs(composer.items)
        self.composer = nil
        previewURL = nil
        cleanupPreviewTempDir()
        NotificationManager.shared.requestAuthorizationIfNeeded()
        let progress = Progress(totalUnitCount: max(totalSize(of: composer.items), 1))
        let task = ExtractionTask(name: dest.lastPathComponent, destination: dest, status: .running, progress: progress)
        tasks.insert(task, at: 0)
        Task {
            defer { releaseComposerAccess() }
            let accessing = urls.map { ($0, $0.startAccessingSecurityScopedResource()) }
            defer { for (url, did) in accessing where did { url.stopAccessingSecurityScopedResource() } }
            do {
                let count = try await archiveService.createArchive(from: sources, to: dest, progress: progress, password: password, compressionLevel: AppSettings.shared.compressionLevel.value, filter: AppSettings.shared.compressionFilter)
                updateTask(task.id, status: .done(count))
                guard AppSettings.shared.notifyOnCompletion else { return }
                NotificationManager.shared.post(
                    id: task.id.uuidString,
                    title: AppSettings.shared.tr("notify.compress_done"),
                    body: AppSettings.shared.tr("notify.compress_done_body", Int64(count), dest.lastPathComponent),
                    destination: dest
                )
            } catch {
                HiZipLogger.failure(error, operation: "compress")
                updateTask(task.id, status: .failed(error.localizedDescription))
                guard AppSettings.shared.notifyOnCompletion else { return }
                NotificationManager.shared.post(
                    id: task.id.uuidString,
                    title: AppSettings.shared.tr("notify.compress_failed"),
                    body: "\(dest.lastPathComponent) · \(error.localizedDescription)",
                    destination: dest
                )
            }
        }
    }

    private func totalSize(of nodes: [ComposerNode]) -> Int64 {
        var total: Int64 = 0
        for node in nodes {
            if let url = node.source {
                if !node.sourceIsDirectory {
                    total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                } else if let children = node.children {
                    total += totalSize(of: children)
                } else {
                    total += diskSize(of: url)
                }
            } else {
                total += totalSize(of: node.children ?? [])
            }
        }
        return total
    }

    private func diskSize(of directory: URL) -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        guard let enumerator = fm.enumerator(atPath: directory.path(percentEncoded: false)) else { return 0 }
        for case let relative as String in enumerator {
            let url = directory.appendingPathComponent(relative)
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]),
                  values.isDirectory == false else { continue }
            total += Int64(values.fileSize ?? 0)
        }
        return total
    }

    // MARK: - Password

    @MainActor
    private func withPassword<T>(archiveName: String, _ body: (String?) async throws -> T) async throws -> T {
        while true {
            do {
                return try await body(archivePassword)
            } catch let error as HiZipError {
                let retry: Bool
                switch error {
                case .passwordRequired: retry = false
                case .passwordIncorrect: retry = true
                default: throw error
                }
                archivePassword = nil
                guard let password = promptForPassword(archiveName: archiveName, retry: retry) else {
                    throw HiZipError.cancelled
                }
                archivePassword = password
            }
        }
    }

    @MainActor
    private func promptForPassword(archiveName: String, retry: Bool) -> String? {
        let alert = NSAlert()
        alert.messageText = AppSettings.shared.tr(retry ? "password.retry_title" : "password.required_title")
        alert.informativeText = AppSettings.shared.tr("password.prompt", archiveName)
        alert.addButton(withTitle: AppSettings.shared.tr("common.ok"))
        alert.addButton(withTitle: AppSettings.shared.tr("common.cancel"))
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return nil }
        return field.stringValue
    }

    // MARK: - Extraction

    @MainActor
    @discardableResult
    func extract(to dest: URL, paths: [String]? = nil, accessURL: URL? = nil) -> Task<Void, Never>? {
        guard let doc = document else { return nil }
        let extractionPaths = normalizedSelectionPaths(paths)
        let outputDestination = extractionDestination(in: dest, paths: extractionPaths)
        let appConflicts = applicationConflicts(paths: extractionPaths, destination: outputDestination)
        guard let replacements = confirmReplacingApplications(appConflicts) else { return nil }
        NotificationManager.shared.requestAuthorizationIfNeeded()
        let task = ExtractionTask(name: doc.url.lastPathComponent, destination: outputDestination, status: .running, progress: Progress(totalUnitCount: extractTotal(paths: extractionPaths)))
        tasks.insert(task, at: 0)
        let progress = task.progress
        let extractionTask = Task { @MainActor in
            let scoped = accessURL?.startAccessingSecurityScopedResource() ?? false
            defer { if scoped { accessURL?.stopAccessingSecurityScopedResource() } }
            let accessing = dest.startAccessingSecurityScopedResource()
            defer { if accessing { dest.stopAccessingSecurityScopedResource() } }
            do {
                let count = try await withPassword(archiveName: doc.url.lastPathComponent) { password in
                    try await archiveService.extract(doc.url, matching: extractionPaths, to: outputDestination, password: password, progress: progress, skipJunkFiles: !AppSettings.shared.keepArchiveJunk, replaceTopLevelNames: replacements, flattenSelectedPaths: true)
                }
                updateTask(task.id, status: .done(count))
                if AppSettings.shared.revealAfterExtract {
                    NSWorkspace.shared.activateFileViewerSelecting([outputDestination])
                }
                guard AppSettings.shared.notifyOnCompletion else { return }
                NotificationManager.shared.post(
                    id: task.id.uuidString,
                    title: AppSettings.shared.tr("notify.extract_done"),
                    body: AppSettings.shared.tr("notify.extract_done_body", task.name, Int64(count), outputDestination.lastPathComponent),
                    destination: outputDestination
                )
            } catch HiZipError.cancelled {
                tasks.removeAll { $0.id == task.id }
            } catch {
                HiZipLogger.failure(error, operation: "extract")
                updateTask(task.id, status: .failed(error.localizedDescription))
                guard AppSettings.shared.notifyOnCompletion else { return }
                NotificationManager.shared.post(
                    id: task.id.uuidString,
                    title: AppSettings.shared.tr("notify.extract_failed"),
                    body: "\(task.name) · \(error.localizedDescription)",
                    destination: outputDestination
                )
            }
        }
        return extractionTask
    }

    @MainActor
    func extractWithPanel(paths: [String]? = nil) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = AppSettings.shared.tr("extract.panel_prompt")
        panel.message = AppSettings.shared.tr("extract.panel_message")
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        extract(to: dest, paths: paths)
    }

    private func extractTotal(paths: [String]?) -> Int64 {
        guard let paths else { return max(document?.totalSize ?? 0, 1) }
        let total = itemSizes.reduce(0) { total, entry in
            paths.contains { entry.key == $0 || entry.key.hasPrefix($0 + "/") } ? total + entry.value : total
        }
        return max(total, 1)
    }

    private func updateTask(_ id: ExtractionTask.ID, status: ExtractionTask.Status) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].status = status
        if case .done = status {
            Task {
                try? await Task.sleep(for: .seconds(3))
                guard let current = tasks.firstIndex(where: { $0.id == id }),
                      case .done = tasks[current].status else { return }
                tasks.remove(at: current)
            }
        }
    }

    func reveal(_ task: ExtractionTask) {
        NSWorkspace.shared.activateFileViewerSelecting([task.destination])
    }

    // MARK: - Temp cleanup

    private static let tempDirNames = ArchiveTemporaryPurpose.allCases.map(\.rawValue)

    static func cleanStaleTempDirectories() {
        let tmp = FileManager.default.temporaryDirectory
        for name in tempDirNames {
            try? FileManager.default.removeItem(at: tmp.appendingPathComponent(name, isDirectory: true))
        }
    }

    @MainActor
    func cleanupPreviewTempDir() {
        if let dir = previewTempDir {
            try? FileManager.default.removeItem(at: dir)
            previewTempDir = nil
        }
    }

    // MARK: - Preview

    @MainActor
    func updatePreview() {
        guard selection.count == 1,
              let path = selection.first,
              itemKinds[path] != nil,
              let doc = document else {
            previewURL = nil
            isPreparingPreview = false
            QuickLookPanelController.shared.update(url: nil)
            return
        }
        isPreparingPreview = true
        let requestedSelection = selection
        Task {
            do {
                let temporary = try await withPassword(archiveName: doc.url.lastPathComponent) { password in
                    try await archiveService.extractTemporaryFile(from: doc.url, path: path, purpose: .preview, password: password)
                }
                guard selection == requestedSelection else {
                    try? FileManager.default.removeItem(at: temporary.directory)
                    return
                }
                if let old = previewTempDir {
                    try? FileManager.default.removeItem(at: old)
                }
                previewTempDir = temporary.directory
                previewURL = temporary.file
                QuickLookPanelController.shared.update(url: previewURL)
            } catch HiZipError.cancelled {
                previewURL = nil
            } catch {
                HiZipLogger.failure(error, operation: "preview")
                errorMessage = error.localizedDescription
            }
            isPreparingPreview = false
        }
    }

    @MainActor
    func toggleQuickLookPanel() {
        if QuickLookPanelController.shared.isVisible {
            QuickLookPanelController.shared.update(url: nil)
        } else if let url = previewURL {
            QuickLookPanelController.shared.toggle(url: url)
        }
    }

    // MARK: - Open single file

    @MainActor
    func openFileInArchive(_ path: String) {
        guard let doc = document else { return }
        Task {
            do {
                let temporary = try await withPassword(archiveName: doc.url.lastPathComponent) { password in
                    try await archiveService.extractTemporaryFile(from: doc.url, path: path, purpose: .open, password: password)
                }
                NSWorkspace.shared.open(temporary.file)
            } catch HiZipError.cancelled {
            } catch {
                HiZipLogger.failure(error, operation: "open")
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Drag out

    @MainActor
    func makeFilePromise(path: String, isDirectory: Bool) -> NSPasteboardWriting? {
        guard let doc = document else { return nil }
        guard !selection.contains(where: { $0 != path && path.hasPrefix($0 + "/") }) else { return nil }
        let ext = (path as NSString).pathExtension
        let fileType: String
        if isDirectory {
            fileType = UTType.folder.identifier
        } else {
            fileType = ext.isEmpty ? UTType.data.identifier : (UTType(filenameExtension: ext)?.identifier ?? UTType.data.identifier)
        }
        let name = URL(fileURLWithPath: path).lastPathComponent
        let archiveURL = doc.url
        let password = archivePassword
        let delegate = ArchivePromiseDelegate(fileName: name) { destDir, completion in
            Task {
                do {
                    let temporary = try await self.archiveService.extractTemporaryFile(
                        from: archiveURL,
                        path: path,
                        purpose: .promise,
                        password: password,
                        flattenSelectedPaths: true
                    )
                    let source = temporary.file
                    try FileManager.default.moveItem(at: source, to: destDir)
                    try? FileManager.default.removeItem(at: temporary.directory)
                    completion(nil)
                } catch {
                    HiZipLogger.failure(error, operation: "promise")
                    completion(error)
                }
            }
        }
        let provider = NSFilePromiseProvider(fileType: fileType, delegate: delegate)
        provider.userInfo = delegate
        return provider
    }
}

final class ArchivePromiseDelegate: NSObject, NSFilePromiseProviderDelegate {
    let fileName: String
    let work: (URL, @escaping (Error?) -> Void) -> Void

    init(fileName: String, work: @escaping (URL, @escaping (Error?) -> Void) -> Void) {
        self.fileName = fileName
        self.work = work
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        fileName
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void) {
        work(url, completionHandler)
    }
}
