import AppKit
import Core
import SwiftUI

extension View {
    func heldWhileArchiving(_ isArchiving: Bool) -> some View {
        disabled(isArchiving)
            .overlay { if isArchiving { ArchiveInteractionShield() } }
    }
}

struct ArchiveInteractionShield: NSViewRepresentable {
    func makeNSView(context: Context) -> Shield { Shield() }
    func updateNSView(_ view: Shield, context: Context) {}

    final class Shield: NSView {
        private weak var previousResponder: NSView?

        override var acceptsFirstResponder: Bool { true }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            guard newWindow == nil, let window else { return }
            returnKeyboard(in: window)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            let current = window.firstResponder
            previousResponder = (current as? Shield)?.previousResponder ?? current as? NSView
            window.makeFirstResponder(self)
        }

        private func returnKeyboard(in window: NSWindow) {
            let shieldHeldIt = window.firstResponder === self
            Task { @MainActor [weak window, weak previousResponder] in
                guard let window, let previousResponder, ArchiveFocus.returnsKeyboard(
                    shieldHeldIt: shieldHeldIt,
                    isUnclaimed: window.firstResponder === window,
                    ownerIsInWindow: previousResponder.window === window
                ) else { return }
                window.makeFirstResponder(previousResponder)
            }
        }

        override func keyDown(with event: NSEvent) {}
        override func mouseDown(with event: NSEvent) {}
        override func rightMouseDown(with event: NSEvent) {}
    }
}
