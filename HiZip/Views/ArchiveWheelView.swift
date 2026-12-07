import SwiftUI

enum ArchiveWheelAction: CaseIterable, Hashable {
    case compress, extract, browse

    var titleKey: String {
        switch self {
        case .compress: "wheel.compress"
        case .extract: "wheel.extract"
        case .browse: "wheel.browse"
        }
    }

    var icon: String {
        switch self {
        case .compress: "archivebox"
        case .extract: "tray.and.arrow.down"
        case .browse: "doc.text.magnifyingglass"
        }
    }

    var angle: Double {
        switch self {
        case .compress: -90
        case .extract: 30
        case .browse: 150
        }
    }

    static func available(for urls: [URL]) -> Set<Self> {
        guard !urls.isEmpty else { return [] }
        let allArchives = urls.allSatisfy {
            ArchiveFormat.matching(url: $0) != nil &&
                (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == false
        }
        guard allArchives else { return [.compress] }
        return urls.count == 1 ? [.compress, .extract, .browse] : [.compress, .extract]
    }
}

@MainActor
@Observable
final class ArchiveWheelSelection {
    var highlighted: ArchiveWheelAction?
}

struct ArchiveWheelView: View {
    static let size: CGFloat = 304
    let title: String
    let available: Set<ArchiveWheelAction>
    let selection: ArchiveWheelSelection
    let pick: (ArchiveWheelAction) -> Void
    let cancel: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appears = false

    var body: some View {
        ZStack {
            ForEach(ArchiveWheelAction.allCases, id: \.self) { action in
                sector(action)
            }
            Button(action: cancel) {
                VStack(spacing: 3) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                    Text(title)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.horizontal, 7)
                .frame(width: 90, height: 90)
                .foregroundStyle(.secondary)
                .background(.regularMaterial, in: Circle())
                .overlay { Circle().strokeBorder(.primary.opacity(0.085)) }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel(AppSettings.shared.tr("common.cancel"))
            .accessibilityValue(title)
            .help(title)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.36 : 0.18), radius: 5, y: 3)
        .frame(width: Self.size, height: Self.size)
        .scaleEffect(reduceMotion || appears ? 1 : 0.96)
        .opacity(appears ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: reduceMotion ? 0.10 : 0.14)) { appears = true } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(AppSettings.shared.tr("wheel.title"))
    }

    private func sector(_ action: ArchiveWheelAction) -> some View {
        let shape = WheelSector(angle: action.angle)
        let enabled = available.contains(action)
        let highlighted = selection.highlighted == action
        let center = Self.size / 2
        let radians: Double = action.angle * Double.pi / 180
        let textRadius: CGFloat = 94
        return Button { pick(action) } label: {
            ZStack {
                shape.fill(.regularMaterial)
                shape.fill(.primary.opacity(highlighted ? (colorScheme == .dark ? 0.20 : 0.11) : 0))
                shape.stroke(.primary.opacity(highlighted ? 0.25 : 0.09), lineWidth: 1)
                VStack(spacing: 5) {
                    Image(systemName: action.icon)
                        .font(.system(size: 21, weight: .medium))
                    Text(AppSettings.shared.tr(action.titleKey))
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(.primary)
                .opacity(enabled ? 1 : 0.36)
                .position(x: center + textRadius * CGFloat(Darwin.cos(radians)), y: center + textRadius * CGFloat(Darwin.sin(radians)))
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .disabled(!enabled)
        .accessibilityAddTraits(highlighted ? .isSelected : [])
    }
}

struct WheelSector: Shape {
    let angle: Double

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = rect.width / 2 - 13, inner: CGFloat = 51
        let start = angle - 56, end = angle + 56
        func point(_ radius: CGFloat, _ angle: Double) -> CGPoint {
            let radians: Double = angle * Double.pi / 180
            return CGPoint(x: center.x + radius * CGFloat(Darwin.cos(radians)), y: center.y + radius * CGFloat(Darwin.sin(radians)))
        }
        var path = Path()
        path.move(to: point(outer, start + 3))
        path.addArc(center: center, radius: outer, startAngle: .degrees(start + 3), endAngle: .degrees(end - 3), clockwise: false)
        path.addQuadCurve(to: point(outer - 8, end), control: point(outer, end))
        path.addLine(to: point(inner + 7, end))
        path.addQuadCurve(to: point(inner, end - 7), control: point(inner, end))
        path.addArc(center: center, radius: inner, startAngle: .degrees(end - 7), endAngle: .degrees(start + 7), clockwise: true)
        path.addQuadCurve(to: point(inner + 7, start), control: point(inner, start))
        path.addLine(to: point(outer - 8, start))
        path.addQuadCurve(to: point(outer, start + 3), control: point(outer, start))
        path.closeSubpath()
        return path
    }

}
