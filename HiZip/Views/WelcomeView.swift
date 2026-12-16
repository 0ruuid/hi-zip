import SwiftUI

struct WelcomeView: View {
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 108, height: 108)
                .scaleEffect(targeted && !reduceMotion ? 1.06 : 1)
                .accessibilityHidden(true)
            Text("HiZip")
                .font(.system(size: 27, weight: .bold, design: .rounded))
            Text(settings.tr("welcome.subtitle"))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
                .padding(.bottom, 24)
            VStack(spacing: 8) {
                action("menu.open_archive", icon: "folder", shortcut: "⌘O") { state.showImporter = true }
                action("welcome.new_archive", icon: "plus.square", shortcut: "⌘N", perform: state.newArchive)
            }
            .frame(width: 270)
        }
        .padding(.bottom, 38)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if targeted {
                let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
                shape.fill(Color.accentColor.opacity(0.045))
                    .overlay { shape.strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [7, 5])) }
                    .padding(12)
            }
        }
        .contentShape(Rectangle())
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: targeted)
        .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty, urls.allSatisfy(\.isFileURL), !state.isLoading,
                  state.document == nil, state.composer == nil else { return false }
            if ArchiveWheelAction.available(for: urls).contains(.browse) {
                state.open(url: urls[0])
            } else {
                state.newArchive(with: urls)
            }
            return true
        } isTargeted: { targeted = $0 }
    }

    private func action(_ key: String, icon: String, shortcut: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 22)
                Text(settings.tr(key)).font(.body.weight(.medium))
                Spacer()
                Text(shortcut).foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
        }
        .buttonStyle(WelcomeActionStyle())
    }
}

private struct WelcomeActionStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        configuration.label
            .background {
                shape.fill(Color(nsColor: .controlBackgroundColor))
                    .shadow(color: .black.opacity(0.055), radius: 3, y: 1)
                shape.fill(Color.accentColor.opacity(configuration.isPressed ? 0.16 : hovered ? 0.075 : 0))
                shape.strokeBorder(.primary.opacity(0.08))
            }
            .contentShape(shape)
            .onHover { hovered = $0 }
    }
}
