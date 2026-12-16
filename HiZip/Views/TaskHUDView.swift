import SwiftUI

@Observable
final class TaskHUDMotion {
    var expansion: CGFloat = 0
}

struct TaskHUDView: View {
    // Leave room for the spring to overshoot and for the shadow to follow the capsule.
    static let size = CGSize(width: 446, height: 114)
    let task: ExtractionTask
    let motion: TaskHUDMotion
    let didMount: () -> Void
    let dismiss: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let settings = AppSettings.shared

    private var accent: Color {
        switch task.status {
        case .running: task.operation == .compress ? Color(red: 1, green: 0.71, blue: 0.35) : .cyan
        case .done: .mint
        case .failed: .red
        }
    }

    private var symbol: String {
        switch task.status {
        case .running: task.operation == .compress ? "archivebox.fill" : "tray.and.arrow.down.fill"
        case .done: "checkmark"
        case .failed: "exclamationmark"
        }
    }

    private var title: String {
        let compress = task.operation == .compress
        switch task.status {
        case .running: return settings.tr(compress ? "notify.compress_running" : "notify.extract_running")
        case .done: return settings.tr(compress ? "notify.compress_done" : "notify.extract_done")
        case .failed: return settings.tr(compress ? "notify.compress_failed" : "notify.extract_failed")
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(accent)
                .frame(width: 44, height: 44)
                .background(accent.opacity(0.16), in: Circle())
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
            if case .done = task.status {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([task.destination])
                    dismiss()
                } label: {
                    details.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(settings.tr("task.reveal"))
                .accessibilityHint(settings.tr("task.reveal"))
            } else {
                details
            }
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.75))
                    .frame(width: 24, height: 24)
                    .background(.white.opacity(0.12), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(settings.tr("notify.dismiss"))
            .help(settings.tr("notify.dismiss"))
        }
        .padding(.horizontal, 18)
        .frame(width: 394, height: 88)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .modifier(TaskHUDCapsule(expansion: motion.expansion))
        .task {
            // Give the host a layout pass in its collapsed state before animating.
            try? await Task.sleep(for: .milliseconds(24))
            guard !Task.isCancelled else { return }
            didMount()
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 0)
                if case .done(let count) = task.status {
                    Text(settings.tr("composer.item_count", Int64(count))).font(.callout)
                    Image(systemName: "arrow.up.right").font(.caption.bold())
                }
            }
            .foregroundStyle(task.isRunning ? .white : accent)
            Text(task.name).font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.76)).lineLimit(1).truncationMode(.middle)
            if task.isRunning {
                // Sample the shared byte counter without queuing UI work for every write.
                TimelineView(.periodic(from: .now, by: 0.15)) { _ in
                    if let progress = task.progress, progress.totalUnitCount > 0 {
                        let fraction = min(1, max(0, progress.fractionCompleted))
                        HStack(spacing: 10) {
                            GeometryReader { proxy in
                                Capsule().fill(.white.opacity(0.19))
                                    .overlay(alignment: .leading) {
                                        Capsule().fill(accent).frame(width: proxy.size.width * fraction)
                                    }
                            }
                            .frame(height: 5)
                            .animation(reduceMotion ? nil : .linear(duration: 0.15), value: fraction)
                            Text(fraction, format: .percent.precision(.fractionLength(0)))
                                .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
                                .foregroundStyle(accent).frame(width: 40, alignment: .trailing)
                        }
                    } else {
                        ProgressView().progressViewStyle(.linear).tint(accent).controlSize(.small)
                    }
                }
            } else if case .failed(let message) = task.status {
                Text(message).font(.callout).foregroundStyle(.white.opacity(0.72)).lineLimit(1).help(message)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TaskHUDCapsule: AnimatableModifier {
    var expansion: CGFloat

    var animatableData: CGFloat {
        get { expansion }
        set { expansion = newValue }
    }

    func body(content: Content) -> some View {
        let amount = max(0, min(expansion, 1.10))
        let width = 52 + 342 * amount
        let height = 12 + 76 * amount
        let contentOpacity = min(1, max(0, (amount - 0.62) / 0.34))
        let shape = RoundedRectangle(cornerRadius: min(28, height / 2), style: .continuous)
        return content
            .opacity(contentOpacity)
            .frame(width: width, height: height, alignment: .top)
            .background(.black)
            .clipShape(shape)
            .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
            .offset(y: (1 - min(1, amount)) * -3)
            .padding(.top, 6)
            .frame(width: TaskHUDView.size.width, height: TaskHUDView.size.height, alignment: .top)
    }
}
