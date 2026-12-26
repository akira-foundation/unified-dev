import SwiftUI

struct ComposerCapsuleGlyph: View {
    var symbol: String
    var tint: Color

    var body: some View {
        Image(systemName: symbol)
            .font(Typo.label)
            .foregroundStyle(tint)
            .padding(.horizontal, Metrics.spacing + Metrics.spacingSmall)
            .padding(.vertical, Metrics.spacingSmall)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
    }
}

extension View {
    func composerCapsule(height: CGFloat?) -> some View {
        buttonStyle(.plain)
            .frame(height: height ?? Metrics.barHeight)
            .clipShape(Capsule())
            .glassEffect(.regular, in: Capsule())
            .overlay { Capsule().strokeBorder(Palette.border, lineWidth: Metrics.outline) }
    }
}
