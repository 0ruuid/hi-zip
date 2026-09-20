import SwiftUI

struct WelcomeView: View {
    @Environment(AppState.self) private var state
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "doc.zipper")
                .font(.system(size: 72))
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.hierarchical)
            Text(settings.tr("welcome.title"))
                .font(.title2)
                .fontWeight(.semibold)
            Text(settings.tr("welcome.subtitle"))
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button(settings.tr("menu.open_archive")) {
                    state.showImporter = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                Button(settings.tr("welcome.new_archive")) {
                    state.newArchive()
                }
                .controlSize(.large)
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
