import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        List {
            Section {
                Button {
                    state.showImporter = true
                } label: {
                    Label(settings.tr("sidebar.open_archive"), systemImage: "folder")
                }
                .buttonStyle(.plain)

                Button {
                    state.newArchive()
                } label: {
                    Label(settings.tr("sidebar.new_archive"), systemImage: "plus.square")
                }
                .buttonStyle(.plain)

                if state.composer == nil {
                    Button {
                        state.extractWithPanel()
                    } label: {
                        Label(settings.tr("sidebar.extract_all"), systemImage: "arrow.down.doc")
                    }
                    .buttonStyle(.plain)
                    .disabled(state.document == nil)

                    Button {
                        state.extractWithPanel(paths: Array(state.selection))
                    } label: {
                        Label {
                            HStack {
                                Text(settings.tr("sidebar.extract_selected"))
                                Spacer()
                                if !state.selection.isEmpty {
                                    Text("\(state.selection.count)")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } icon: {
                            Image(systemName: "doc.on.doc")
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(state.selection.isEmpty)
                }
            }

            Section(settings.tr("sidebar.tasks")) {
                if state.tasks.isEmpty {
                    Text(settings.tr("sidebar.no_tasks"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(state.tasks) { task in
                        TaskRow(task: task)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("HiZip")
    }
}

private struct TaskRow: View {
    let task: ExtractionTask
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        Button {
            if case .done = task.status {
                state.reveal(task)
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(task.name)
                    .font(.callout)
                    .fontWeight(.medium)
                    .lineLimit(1)
                statusDetail
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isRunning)
    }

    @ViewBuilder
    private var statusDetail: some View {
        switch task.status {
        case .running:
            if let progress = task.progress {
                ProgressView(progress)
                    .controlSize(.small)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
                    .controlSize(.small)
            }
        case .done(let count):
            Text(settings.tr("task.done", Int64(count), task.destination.lastPathComponent))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        case .failed(let message):
            Text(settings.tr("task.failed", message))
                .font(.caption)
                .foregroundStyle(.red)
                .lineLimit(2)
        }
    }

    private var isRunning: Bool {
        if case .running = task.status { return true }
        return false
    }
}
