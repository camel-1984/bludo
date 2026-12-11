import SwiftUI

struct DiaryPalette {
    let paper: Color
    let surface: Color
    let ink: Color
    let muted: Color
    let accent: Color
    let edge: Color
    let button: Color

    init(_ scheme: ColorScheme) {
        if scheme == .dark {
            paper = Color(red: 0.14, green: 0.12, blue: 0.11)
            surface = Color(red: 0.19, green: 0.16, blue: 0.14)
            ink = Color(red: 0.98, green: 0.92, blue: 0.84)
            muted = Color(red: 0.79, green: 0.70, blue: 0.62)
            accent = Color(red: 0.93, green: 0.55, blue: 0.46)
            edge = Color(red: 0.38, green: 0.30, blue: 0.25)
            button = Color(red: 0.61, green: 0.23, blue: 0.18)
        } else {
            paper = Color(red: 0.96, green: 0.92, blue: 0.85)
            surface = Color(red: 1.00, green: 0.97, blue: 0.91)
            ink = Color(red: 0.20, green: 0.14, blue: 0.11)
            muted = Color(red: 0.43, green: 0.33, blue: 0.26)
            accent = Color(red: 0.57, green: 0.20, blue: 0.14)
            edge = Color(red: 0.86, green: 0.78, blue: 0.67)
            button = Color(red: 0.58, green: 0.19, blue: 0.14)
        }
    }
}

struct FolkOrnament: View {
    let color: Color

    private static let stitches = [
        "......#......",
        ".....###.....",
        "..#...#...#..",
        "...#..#..#...",
        "....#.#.#....",
        ".#...###...#.",
        "#############",
        ".#...###...#.",
        "....#.#.#....",
        "...#..#..#...",
        "..#...#...#..",
        ".....###.....",
        "......#......",
    ]

    var body: some View {
        Canvas { context, canvas in
            let unit = min(canvas.width, canvas.height) / CGFloat(Self.stitches.count)
            let insetX = (canvas.width - unit * CGFloat(Self.stitches.count)) / 2
            let insetY = (canvas.height - unit * CGFloat(Self.stitches.count)) / 2
            var path = Path()
            for (row, stitches) in Self.stitches.enumerated() {
                for (column, stitch) in stitches.enumerated() where stitch == "#" {
                    path.addRect(CGRect(
                        x: insetX + CGFloat(column) * unit,
                        y: insetY + CGFloat(row) * unit,
                        width: unit * 0.87, height: unit * 0.87
                    ))
                }
            }
            context.fill(path, with: .color(color))
        }
        .accessibilityHidden(true)
    }
}

struct FolkDivider: View {
    let palette: DiaryPalette

    var body: some View {
        HStack(spacing: 9) {
            Rectangle().fill(palette.edge).frame(height: 1)
            Rectangle().fill(palette.accent).frame(width: 4, height: 4).rotationEffect(.degrees(45))
            FolkOrnament(color: palette.accent).frame(width: 13, height: 13)
            Rectangle().fill(palette.accent).frame(width: 4, height: 4).rotationEffect(.degrees(45))
            Rectangle().fill(palette.edge).frame(height: 1)
        }
        .accessibilityHidden(true)
    }
}

struct EmptyDiary: View {
    let palette: DiaryPalette

    var body: some View {
        VStack(spacing: 19) {
            ZStack {
                Circle().fill(palette.paper).padding(4)
                Circle().strokeBorder(palette.edge, lineWidth: 1)
                Circle().strokeBorder(palette.accent.opacity(0.48), lineWidth: 1).padding(9)
                FolkOrnament(color: palette.accent).frame(width: 43, height: 43)
            }
            .frame(width: 96, height: 96)
            .accessibilityHidden(true)

            VStack(spacing: 8) {
                Text("Добавьте первое фото блюда")
                    .font(DiaryTypography.display(30))
                    .foregroundStyle(palette.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Перетащите снимки из Finder или нажмите «Добавить».")
                    .font(DiaryTypography.text(14))
                    .foregroundStyle(palette.muted)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 36)
        .frame(maxWidth: 440)
        .background(palette.surface, in: .rect(cornerRadius: 22))
        .overlay {
            RoundedRectangle(cornerRadius: 22).strokeBorder(palette.edge, lineWidth: 1)
        }
    }
}
