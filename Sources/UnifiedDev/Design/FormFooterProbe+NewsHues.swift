import Core
import SwiftUI

#if DEBUG
extension FormFooterProbe {
    struct NewsHuesScreen: View {
        static let size = CGSize(width: 1_180, height: 900)

        private struct Hue: Identifiable {
            var name: String
            var ink: PaletteInk.Pair
            var id: String { name }
        }

        private struct Accent: Identifiable {
            var name: String
            var light: UInt32
            var dark: UInt32
            var id: String { name }
        }

        private static let hues = [
            Hue(name: "A. Teal", ink: PaletteInk.news),
            Hue(name: "B. Brown", ink: PaletteInk.Pair(light: 0xA2845E, dark: 0xAC8E68)),
            Hue(name: "C. Plum", ink: PaletteInk.Pair(light: 0x7A2E4D, dark: 0xF2A9C4)),
        ]

        private static let accents = [
            Accent(name: "Multicolor", light: PaletteInk.multicolorAccent.light, dark: PaletteInk.multicolorAccent.dark),
            Accent(name: "Blue", light: 0x007AFF, dark: 0x007AFF),
            Accent(name: "Purple", light: 0x953D96, dark: 0xA550A7),
            Accent(name: "Pink", light: 0xF74F9E, dark: 0xF74F9E),
            Accent(name: "Red", light: 0xE0383E, dark: 0xFF5257),
            Accent(name: "Orange", light: 0xF7821B, dark: 0xF7821B),
            Accent(name: "Yellow", light: 0xFFC726, dark: 0xFFC600),
            Accent(name: "Green", light: 0x62BA46, dark: 0x62BA46),
            Accent(name: "Graphite", light: 0x989898, dark: 0x8C8C8C),
        ]

        private static let statuses: [WorkspaceStatus] = [
            .running, .unread, .pullRequestOpen, .checksRunning, .checksFailing, .checksPassed, .merged,
        ]

        @Environment(\.colorScheme) private var scheme

        var body: some View {
            Grid(alignment: .leading, horizontalSpacing: Metrics.gutter, verticalSpacing: Metrics.gutter) {
                GridRow {
                    Text("Running is")
                    ForEach(Self.hues) { Text($0.name).gridCellColumns(1) }
                }
                .font(Typo.bodyEmphasis)
                ForEach(Self.accents) { accent in
                    GridRow {
                        Text(accent.name).font(Typo.body)
                        ForEach(Self.hues) { row(accent: accent, hue: $0) }
                    }
                }
            }
            .foregroundStyle(Palette.textPrimary)
            .padding(Metrics.pane)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }

        private func row(accent: Accent, hue: Hue) -> some View {
            HStack(spacing: Metrics.gutter) {
                ForEach(Self.statuses, id: \.self) { status in
                    mark(status, accent: accent, hue: hue)
                        .scaleEffect(1.8)
                        .frame(width: 34, height: 34)
                }
            }
            .padding(.horizontal, Metrics.spacing)
            .background(Palette.controlStrip, in: .rect(cornerRadius: Metrics.cornerSmall))
        }

        @ViewBuilder
        private func mark(_ status: WorkspaceStatus, accent: Accent, hue: Hue) -> some View {
            let isDark = scheme == .dark
            let running = AccentInk(accent: isDark ? accent.dark : accent.light, isDark: isDark).running
            switch WorkspaceStatusInk(status) {
            case .running:
                PulsingDot(diameter: Metrics.dot, tint: Color(nsColor: NSColor(rgb: running)), isMoving: false)
            case .meaning(.news):
                Image(systemName: WorkspaceStatusGlyph.symbol(for: status))
                    .font(status == .unread ? Typo.micro : Typo.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(nsColor: NSColor(rgb: hue.ink.member(dark: isDark))))
            default:
                WorkspaceStatusGlyph(status: status)
            }
        }
    }
}
#endif
