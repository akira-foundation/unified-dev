import AppKit
import Core
import SwiftUI

extension View {
    func heldWhileArchiving(_ isArchiving: Bool) -> some View {
        modifier(HeldWhileArchiving(isArchiving: isArchiving))
    }
}

private struct HeldWhileArchiving: ViewModifier {
    var isArchiving: Bool
    @State private var hasTakenKeyboard = false

    func body(content: Content) -> some View {
        content
            .disabled(ArchiveFocus.disablesPane(isArchiving: isArchiving, shieldHasTakenKeyboard: hasTakenKeyboard))
            .overlay {
                if isArchiving { ArchiveInteractionShield { hasTakenKeyboard = true } }
            }
            .onChange(of: isArchiving) { _, archiving in
                if !archiving { hasTakenKeyboard = false }
            }
    }
}

struct ArchiveInteractionShield: NSViewRepresentable {
    var onTakingKeyboard: @MainActor () -> Void

    func makeNSView(context: Context) -> Shield { Shield(onTakingKeyboard: onTakingKeyboard) }
    func updateNSView(_ view: Shield, context: Context) {}

    final class Shield: NSView {
        private struct Holder {
            weak var view: NSView?
            var selection: NSRange?
        }

        private let onTakingKeyboard: @MainActor () -> Void
        private var previous = Holder()

        init(onTakingKeyboard: @escaping @MainActor () -> Void) {
            self.onTakingKeyboard = onTakingKeyboard
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override var acceptsFirstResponder: Bool { true }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            guard newWindow == nil, let window else { return }
            returnKeyboard(in: window)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            previous = Self.holder(of: window)
            window.makeFirstResponder(self)
            Task { @MainActor [weak self] in
                guard let self, self.window != nil else { return }
                onTakingKeyboard()
            }
        }

        override func viewDidHide() {
            super.viewDidHide()
            if let window { returnKeyboard(in: window) }
        }

        private static func holder(of window: NSWindow) -> Holder {
            if let shield = window.firstResponder as? Shield { return shield.previous }
            if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
                return Holder(view: editor.delegate as? NSView, selection: editor.selectedRange())
            }
            return Holder(view: window.firstResponder as? NSView)
        }

        private static func standing(in view: NSView?) -> Shield? {
            guard let view else { return nil }
            if let shield = view as? Shield, !shield.isHiddenOrHasHiddenAncestor { return shield }
            return view.subviews.lazy.compactMap { standing(in: $0) }.first
        }

        private static func give(_ holder: Holder, in window: NSWindow) {
            guard window.makeFirstResponder(holder.view),
                  let editor = (holder.view as? NSControl)?.currentEditor(),
                  let selection = ArchiveFocus.selection(holder.selection, inTextOfLength: editor.string.utf16.count)
            else { return }
            editor.selectedRange = selection
        }

        private func returnKeyboard(in window: NSWindow) {
            Task { @MainActor [weak window, previous] in
                guard let window else { return }
                let other = Self.standing(in: window.contentView)
                switch ArchiveFocus.next(
                    isUnclaimed: window.firstResponder === window,
                    anotherShieldStands: other != nil,
                    holderIsInWindow: previous.view?.window === window
                ) {
                case .unchanged: break
                case .otherShield: window.makeFirstResponder(other)
                case .previousHolder: Self.give(previous, in: window)
                }
            }
        }

        override func keyDown(with event: NSEvent) {}
        override func mouseDown(with event: NSEvent) {}
        override func rightMouseDown(with event: NSEvent) {}
    }
}
