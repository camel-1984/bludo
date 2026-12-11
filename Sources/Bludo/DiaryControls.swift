import SwiftUI

struct DiaryGlyph: Shape {
    enum Kind {
        case add, search, folder, back, close, warning, importPhotos, edit, trash, check, more, photo, up
    }

    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()

        func line(_ points: (CGFloat, CGFloat)...) {
            guard let (x, y) = points.first else { return }
            path.move(to: CGPoint(x: x, y: y))
            for (x, y) in points.dropFirst() {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }

        func circle(x: CGFloat, y: CGFloat, radius: CGFloat) {
            path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }

        switch kind {
        case .add:
            line((4, 12), (20, 12))
            line((12, 4), (12, 20))
        case .search:
            circle(x: 10.2, y: 10.2, radius: 6.2)
            line((14.6, 14.6), (20, 20))
        case .folder:
            line((3, 19), (3, 6), (10, 6), (12, 8), (21, 8), (21, 19))
            path.closeSubpath()
            line((3, 11), (21, 11))
        case .back:
            line((19, 12), (5, 12))
            line((11, 6), (5, 12), (11, 18))
        case .close:
            line((6, 6), (18, 18))
            line((18, 6), (6, 18))
        case .warning:
            line((12, 3), (21, 20), (3, 20))
            path.closeSubpath()
            line((12, 9), (12, 13))
            circle(x: 12, y: 16.5, radius: 0.45)
        case .importPhotos:
            line((12, 3), (12, 15))
            line((8, 11), (12, 15), (16, 11))
            line((4, 14), (4, 20), (20, 20), (20, 14))
        case .edit:
            line((4, 20), (5.1, 14.8), (15.7, 4.2), (19.8, 8.3), (9.2, 18.9))
            path.closeSubpath()
            line((13.8, 6.1), (17.9, 10.2))
        case .trash:
            line((4, 7), (20, 7))
            line((9, 7), (9, 4), (15, 4), (15, 7))
            line((6, 7), (7, 21), (17, 21), (18, 7))
            line((10, 11), (10, 17))
            line((14, 11), (14, 17))
        case .check:
            line((4.5, 12), (9.6, 17), (19.5, 7))
        case .more:
            circle(x: 5, y: 12, radius: 0.7)
            circle(x: 12, y: 12, radius: 0.7)
            circle(x: 19, y: 12, radius: 0.7)
        case .photo:
            path.addRoundedRect(in: CGRect(x: 3, y: 4, width: 18, height: 16),
                                cornerSize: CGSize(width: 1.8, height: 1.8))
            circle(x: 8, y: 9, radius: 1.25)
            line((3, 17), (8, 13), (11, 16), (16, 11), (21, 16))
        case .up:
            line((12, 19), (12, 5))
            line((6, 11), (12, 5), (18, 11))
        }

        let scale = min(rect.width, rect.height) / 24
        return path.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                               tx: rect.midX - 12 * scale, ty: rect.midY - 12 * scale))
    }
}

struct DiaryButtonStyle: ButtonStyle {
    enum Kind {
        case primary, secondary
    }

    let palette: DiaryPalette
    var kind: Kind = .secondary
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        Control(label: configuration.label, pressed: configuration.isPressed,
                palette: palette, kind: kind, compact: compact)
    }

    private struct Control: View {
        let label: Configuration.Label
        let pressed: Bool
        let palette: DiaryPalette
        let kind: Kind
        let compact: Bool

        @Environment(\.isEnabled) private var enabled
        @State private var hovered = false

        private var primary: Bool { kind == .primary }

        private var foreground: Color {
            guard enabled else { return palette.muted }
            return primary ? .white : palette.ink
        }

        private var fill: Color {
            guard enabled else { return palette.paper }
            return primary ? palette.button : palette.surface
        }

        private var highlight: Color {
            guard enabled else { return .clear }
            if pressed { return primary ? .black.opacity(0.16) : palette.accent.opacity(0.17) }
            if hovered { return primary ? .white.opacity(0.13) : palette.accent.opacity(0.08) }
            return .clear
        }

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: compact ? 8 : 10)
            label
                .font(DiaryTypography.text(13, weight: .semibold))
                .foregroundStyle(foreground)
                .padding(.horizontal, compact ? 7 : 14)
                .padding(.vertical, compact ? 5 : 8)
                .frame(minWidth: compact ? 30 : nil, minHeight: compact ? 30 : 36)
                .background {
                    shape.fill(fill)
                    shape.fill(highlight)
                    shape.strokeBorder(primary && enabled ? .clear : palette.edge, lineWidth: 1)
                }
                .contentShape(shape)
                .onHover { hovered = $0 }
        }
    }
}

struct DiaryPanel<Content: View>: View {
    let palette: DiaryPalette
    private let content: Content

    init(palette: DiaryPalette, @ViewBuilder content: () -> Content) {
        self.palette = palette
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 16) {
            FolkDivider(palette: palette)
            content
        }
        .padding(22)
        .background(palette.surface, in: .rect(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20).strokeBorder(palette.edge, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.20), radius: 22, x: 0, y: 8)
    }
}
