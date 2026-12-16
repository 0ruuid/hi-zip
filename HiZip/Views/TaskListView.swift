import SwiftUI

struct TaskListButton: View {
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings
    @State private var presented = false

    var body: some View {
        Button { presented.toggle() } label: {
            if let running = state.tasks.first(where: \.isRunning) {
                if let progress = running.progress {
                    ProgressView(progress).progressViewStyle(.circular).controlSize(.small)
                } else {
                    ProgressView().controlSize(.small)
                }
            } else {
                Image(systemName: "list.bullet.rectangle")
                    .overlay(alignment: .topTrailing) {
                        if let last = state.tasks.first {
                            Circle().fill(badgeColor(last)).frame(width: 7, height: 7).offset(x: 3, y: -3)
                        }
                    }
            }
        }
        .buttonStyle(ArchiveChromeButtonStyle(iconOnly: true, emphasized: presented))
        .accessibilityLabel(settings.tr("sidebar.tasks"))
        .help(settings.tr("sidebar.tasks"))
        .popover(isPresented: $presented, arrowEdge: .bottom) { TaskListView() }
    }

    private func badgeColor(_ task: ExtractionTask) -> Color {
        if case .failed = task.status { return .red }
        return .green
    }
}

struct TaskListView: View {
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(settings.tr("sidebar.tasks")).font(.headline)
                Spacer()
                if state.tasks.contains(where: { !$0.isRunning }) {
                    Button(settings.tr("sidebar.clear_finished")) {
                        state.tasks.removeAll { !$0.isRunning }
                    }
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 26)
            if state.tasks.isEmpty {
                Text(settings.tr("sidebar.no_tasks"))
                    .foregroundStyle(.secondary)
                    .frame(height: 64)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(state.tasks) { task in TaskRow(task: task) }
                    }
                }
                .frame(height: min(300, CGFloat(state.tasks.count) * 56))
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(10)
        .frame(width: 322)
    }
}

private struct TaskRow: View {
    let task: ExtractionTask
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings
    @State private var hovered = false

    var body: some View {
        if case .done = task.status {
            Button { state.reveal(task) } label: {
                row.background(.primary.opacity(hovered ? 0.07 : 0), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .help(settings.tr("task.reveal"))
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(task.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                switch task.status {
                case .running:
                    if let progress = task.progress {
                        ProgressView(progress).controlSize(.small)
                    } else {
                        ProgressView().progressViewStyle(.linear).controlSize(.small)
                    }
                case .done(let count):
                    Text(settings.tr("task.done", Int64(count), task.destination.lastPathComponent))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                case .failed(let message):
                    Text(settings.tr("task.failed", message))
                        .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if case .done = task.status {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    .accessibilityLabel(settings.tr("task.reveal"))
            }
        }
        .padding(8)
        .contentShape(Rectangle())
    }
}
