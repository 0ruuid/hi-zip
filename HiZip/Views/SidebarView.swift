import SwiftUI

struct SidebarView: View {
    var topInset: CGFloat = 52
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                if let url = state.composer?.destination ?? state.document?.url {
                    Label(settings.tr(state.composer == nil ? "browser.current_archive" : "composer.title"),
                          systemImage: state.composer == nil ? "doc.zipper" : "shippingbox")
                        .font(.callout.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .frame(height: 30)
                        .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                        .help(url.lastPathComponent)
                }
                Button {
                    state.newArchive()
                } label: {
                    Label(settings.tr("sidebar.new_archive"), systemImage: "plus.square")
                        .font(.callout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(state.composer != nil)

                Text(settings.tr("sidebar.tasks"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.top, 18)
                    .accessibilityAddTraits(.isHeader)
                taskRows
                    .font(.callout)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .padding(.top, topInset)
    }

    @ViewBuilder private var taskRows: some View {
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
                    .truncationMode(.middle)
                    .help(task.name)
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
            let detail = settings.tr("task.done", Int64(count), task.destination.lastPathComponent)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(detail)
        case .failed(let message):
            Text(settings.tr("task.failed", message))
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var isRunning: Bool {
        if case .running = task.status { return true }
        return false
    }
}
