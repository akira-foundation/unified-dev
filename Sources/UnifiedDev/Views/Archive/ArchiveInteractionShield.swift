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
            previousResponder = Self.holder(of: window)
            window.makeFirstResponder(self)
        }

        override func viewDidHide() {
            super.viewDidHide()
            if let window { returnKeyboard(in: window) }
        }

        private static func holder(of window: NSWindow) -> NSView? {
            if let shield = window.firstResponder as? Shield { return shield.previousResponder }
            if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
                return editor.delegate as? NSView
            }
            return window.firstResponder as? NSView
        }

        private static func standing(in view: NSView?) -> Shield? {
            guard let view else { return nil }
            if let shield = view as? Shield, !shield.isHiddenOrHasHiddenAncestor { return shield }
            return view.subviews.lazy.compactMap { standing(in: $0) }.first
        }

        private func returnKeyboard(in window: NSWindow) {
            Task { @MainActor [weak window, weak previousResponder] in
                guard let window else { return }
                let other = Self.standing(in: window.contentView)
                switch ArchiveFocus.next(
                    isUnclaimed: window.firstResponder === window,
                    anotherShieldStands: other != nil,
                    holderIsInWindow: previousResponder?.window === window
                ) {
                case .unchanged: break
                case .otherShield: window.makeFirstResponder(other)
                case .previousHolder: window.makeFirstResponder(previousResponder)
                }
            }
        }

        override func keyDown(with event: NSEvent) {}
        override func mouseDown(with event: NSEvent) {}
        override func rightMouseDown(with event: NSEvent) {}
    }
}
