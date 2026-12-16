import SwiftUI

/// The automatic option shows the same archive window in both appearances.
struct AppearancePreview: View {
    let choice: AppSettings.Appearance

    var body: some View {
        ZStack {
            window(dark: choice == .dark)
            if choice == .system {
                window(dark: true)
                    .mask { HStack(spacing: 0) { Color.clear; Color.black } }
            }
        }
        .frame(width: 130, height: 82)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }

    private func window(dark: Bool) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 2) {
                ForEach([Color.red, .yellow, .green], id: \.self) { color in
                    Circle().fill(color).frame(width: 3, height: 3)
                }
                Capsule().fill(.secondary.opacity(0.45)).frame(width: 21, height: 3).padding(.leading, 2)
                Spacer()
                Capsule().fill(.tint).frame(width: 16, height: 5)
            }
            .padding(.horizontal, 2)
            HStack(spacing: 5) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(0..<4) { i in
                        HStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(i < 2 ? Color.blue.opacity(0.65) : .secondary.opacity(0.4))
                                .frame(width: 6, height: 5)
                            Capsule().fill(.secondary.opacity(0.32)).frame(width: i.isMultiple(of: 2) ? 29 : 20, height: 3)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(6)
                .frame(maxHeight: .infinity)
                .background(dark ? Color(white: 0.16) : .white, in: RoundedRectangle(cornerRadius: 4))
                Image(systemName: "doc.text")
                    .font(.system(size: 17)).foregroundStyle(.secondary.opacity(0.72))
                    .frame(width: 27)
            }
        }
        .padding(4)
        .background(dark ? Color(white: 0.28) : Color(white: 0.92), in: RoundedRectangle(cornerRadius: 6))
        .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
        .padding(9)
        .background(dark ? Color(red: 0.19, green: 0.26, blue: 0.39) : Color(red: 0.79, green: 0.87, blue: 0.98))
        .environment(\.colorScheme, dark ? .dark : .light)
    }
}
