import AppKit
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
        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.makeFirstResponder(self)
        }
        override func keyDown(with event: NSEvent) {}
        override func mouseDown(with event: NSEvent) {}
        override func rightMouseDown(with event: NSEvent) {}
    }
}
