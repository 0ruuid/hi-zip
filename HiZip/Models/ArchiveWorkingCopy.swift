import AppKit

/// Poll the working copy, not the editor process: editors may save by replacing the file.
@MainActor
final class ArchiveWorkingCopy {
    let archive: URL
    let path: String
    let file: URL
    var archiveRevision: ArchiveRevision
    var hasPendingChanges: Bool { (try? ArchiveRevision(file, trackMetadata: true)) != savedRevision }
    private var savedRevision: ArchiveRevision
    private var observedRevision: ArchiveRevision?
    private var task: Task<Void, Never>?

    init(archive: URL, path: String, file: URL, archiveRevision: ArchiveRevision) throws {
        self.archive = archive
        self.path = path
        self.file = file
        self.archiveRevision = archiveRevision
        savedRevision = try ArchiveRevision(file, trackMetadata: true)
    }

    func start(write: @escaping @MainActor (ArchiveWorkingCopy, ArchiveRevision) async -> Bool) {
        task = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
                guard let self else { return }
                let current = try? ArchiveRevision(file, trackMetadata: true)
                if let current, current == observedRevision, current != savedRevision {
                    if await write(self, current) { savedRevision = current }
                }
                observedRevision = current
            }
        }
    }

    func stop() { task?.cancel() }

    deinit { task?.cancel() }
}
