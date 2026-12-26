import SwiftUI
import Core

struct ComposerFastModeToggle: View {
    var controls: ComposerControls
    var codexSpeed: CodexSpeed?
    var codexSpeedFailed: Bool
    var height: CGFloat?
    var onChange: @MainActor (Bool) -> Void

    var body: some View {
        let availability = controls.fastModeAvailability(
            codexSpeed: codexSpeed, codexSpeedFailed: codexSpeedFailed
        )
        if availability != .unavailable {
            let isOn = controls.isFast(codexSpeed: codexSpeed)
            Button { onChange(!isOn) } label: {
                ComposerCapsuleGlyph(
                    symbol: isOn ? "bolt.fill" : "bolt", tint: isOn ? Palette.warning : Palette.textSecondary
                )
            }
            .composerCapsule(height: height)
            .disabled(availability == .loading)
            .help(controls.fastModeHelp(availability: availability))
            .accessibilityLabel("Fast mode")
            .accessibilityAddTraits(.isToggle)
            .accessibilityValue(controls.fastModeState(availability: availability, codexSpeed: codexSpeed))
        }
    }
}
