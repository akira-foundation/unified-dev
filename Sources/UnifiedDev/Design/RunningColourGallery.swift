import SwiftUI
import Core

struct RunningColourGallery: View {
    private static let states: [Mark] = [
        Mark(status: .running, name: "Working"),
        Mark(status: .unread, name: "Unread"),
        Mark(status: .pullRequestOpen, name: "Pull request open"),
        Mark(status: .checksPassed, name: "Checks passed"),
        Mark(status: .checksRunning, name: "Checks running"),
        Mark(status: .checksFailing, name: "Checks failing"),
        Mark(status: .merged, name: "Merged"),
    ]

    private static let needingAttention: [Mark] = [
        Mark(status: .awaitingPermission, name: "Awaiting permission"),
        Mark(status: .conflicted, name: "Conflicted"),
        Mark(status: .setupFailed, name: "Setup failed"),
    ]

    private struct Mark: Identifiable {
        let status: WorkspaceStatus
        let name: String
        var id: WorkspaceStatus { status }
    }

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Running, against what it sits beside")
                    .font(Typo.title)
                Text("What the busy mark has to be told from, and the hues they are drawn in.")
                    .font(Typo.label)
                    .foregroundStyle(Palette.textSecondary)
            }

            column
            enlarged
            elsewhere
            swatches
        }
        .padding(Metrics.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.surface)
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Down the sidebar, at 260 points")
                .font(Typo.label)
                .foregroundStyle(Palette.textSecondary)
            VStack(spacing: 0) {
                ForEach(Self.states + Self.needingAttention) { mark in
                    sidebarRow(mark.name) { WorkspaceStatusGlyph(status: mark.status) }
                }
                sidebarRow("Orchestrator") { WorkspaceRoleGlyph(symbol: SidebarRoleMark.orchestrator) }
            }
            .background(Palette.controlStrip)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func sidebarRow<Glyph: View>(_ name: String, @ViewBuilder glyph: () -> Glyph) -> some View {
        HStack(spacing: Metrics.spacing) {
            glyph()
            Text(name)
                .font(Typo.body)
                .foregroundStyle(Palette.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
        .frame(width: Metrics.sidebarWidth, height: 32)
    }

    private var enlarged: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("The same marks, six times")
                .font(Typo.label)
                .foregroundStyle(Palette.textSecondary)
            HStack(alignment: .top, spacing: 24) {
                ForEach(Self.states) { mark in
                    VStack(spacing: 6) {
                        WorkspaceStatusGlyph(status: mark.status)
                            .scaleEffect(6, anchor: .center)
                            .frame(width: Metrics.glyph * 6, height: Metrics.glyph * 6)
                            .background(Palette.surfaceSunken)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text(mark.name)
                            .font(Typo.micro)
                            .foregroundStyle(Palette.textSecondary)
                    }
                }
            }
        }
    }

    private var elsewhere: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("On a tab, and above a user's own message")
                .font(Typo.label)
                .foregroundStyle(Palette.textSecondary)
            Text("Held still: what Reduce Motion draws, and the only figure a render can photograph.")
                .font(Typo.micro)
                .foregroundStyle(Palette.textSecondary)

            HStack(spacing: 10) {
                tab { ActivityDot(isActive: true) }
                tab { WorkspaceStatusGlyph(status: .checksPassed) }
                Spacer(minLength: 0)
            }

            bubble
        }
    }

    private var bubble: some View {
        HStack {
            Spacer(minLength: 0)
            Text("Have another look at the transcript stutter")
                .font(Typo.body)
                .foregroundStyle(Palette.textInverted)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Palette.accentFill, in: RoundedRectangle(cornerRadius: 12))
        }
        .frame(width: Self.ruleWidth)
    }

    private static let ruleWidth: CGFloat = 760

    private func tab<Content: View>(@ViewBuilder mark: () -> Content) -> some View {
        HStack(spacing: Metrics.spacingSmall) {
            mark()
            Text("Chat")
                .font(Typo.label)
                .foregroundStyle(Palette.textPrimary)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(Palette.surfaceSunken)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private var swatches: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("The hues, in this appearance")
                .font(Typo.label)
                .foregroundStyle(Palette.textSecondary)
            HStack(spacing: 12) {
                swatch("running", Palette.running)
                swatch("news", Palette.news, PaletteInk.news)
                swatch("positive", Palette.positive, PaletteInk.positive)
                swatch("warning", Palette.warning, PaletteInk.warning)
                swatch("negative", Palette.negative, PaletteInk.negative)
                swatch("merged", Palette.merged, PaletteInk.merged)
                swatch("textTertiary", Palette.textTertiary, PaletteInk.textTertiary)
                swatch("multicolorAccent", Palette.dynamic(PaletteInk.multicolorAccent), PaletteInk.multicolorAccent)
            }
        }
    }

    private func swatch(_ name: String, _ colour: Color, _ ink: PaletteInk.Pair? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(colour)
                .frame(width: 96, height: 44)
            Text(name)
                .font(Typo.micro)
                .foregroundStyle(Palette.textSecondary)
            Text(ink.map { Self.hex($0.member(dark: colorScheme == .dark)) } ?? "the accent")
                .font(Typo.codeTiny)
                .foregroundStyle(Palette.textTertiary)
        }
    }

    private static func hex(_ value: UInt32) -> String {
        let digits = String(value, radix: 16, uppercase: true)
        return "#" + String(repeating: "0", count: max(0, 6 - digits.count)) + digits
    }
}

extension Gallery {
    static let runningColour = Gallery(
        name: "running-colour",
        title: "Running, against what it sits beside",
        size: CGSize(width: 1_000, height: 1_240),
        needsFocus: false,
        view: { _ in AnyView(RunningColourGallery()) }
    )
}
