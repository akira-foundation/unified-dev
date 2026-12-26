import SwiftUI

struct ComposerDictationControl {
    var isListening: Bool
    var failure: String?
    var onToggle: @MainActor () -> Void
    var onDismissFailure: @MainActor () -> Void
}

struct ComposerDictationButton: View {
    static let label = "Dictate"

    var control: ComposerDictationControl
    var height: CGFloat?

    var body: some View {
        Button(action: control.onToggle) {
            ComposerCapsuleGlyph(
                symbol: control.isListening ? "mic.fill" : "mic",
                tint: control.isListening ? Palette.accent : Palette.textSecondary
            )
            .symbolEffect(.pulse, isActive: control.isListening)
        }
        .composerCapsule(height: height)
        .help(control.isListening ? "Stop dictating" : Self.label)
        .accessibilityLabel(Self.label)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(control.isListening ? "Listening" : "Off")
        .alert(
            control.failure ?? "",
            isPresented: Binding(
                get: { control.failure != nil },
                set: { isShown in if !isShown { control.onDismissFailure() } }
            )
        ) {}
    }
}
