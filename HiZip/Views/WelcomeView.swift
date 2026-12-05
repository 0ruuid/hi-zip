import SwiftUI

struct WelcomeView: View {
    let dropTargeted: Bool
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.zipper")
                .font(.system(size: 42, weight: .light))
                .frame(width: 76, height: 76)
                .background(.primary.opacity(dropTargeted ? 0.13 : 0.055), in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(dropTargeted ? .primary : .secondary)
                .accessibilityHidden(true)
            Text(settings.tr("welcome.title"))
                .font(.system(size: 21, weight: .semibold))
                .padding(.top, 5)
            Text(settings.tr("welcome.subtitle"))
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button(settings.tr("menu.open_archive")) {
                    state.showImporter = true
                }
                .buttonStyle(ArchiveChromeButtonStyle(emphasized: true))
                Button(settings.tr("welcome.new_archive")) {
                    state.newArchive()
                }
                .buttonStyle(ArchiveChromeButtonStyle())
            }
            .padding(.top, 5)
        }
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
