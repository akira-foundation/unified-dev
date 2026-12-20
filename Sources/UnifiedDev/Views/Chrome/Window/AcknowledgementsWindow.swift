import AppKit
import SwiftUI
import Core

@MainActor
enum AcknowledgementsWindow {
    private static let size = NSSize(width: 560, height: 620)
    private static let minimum = NSSize(width: 420, height: 320)

    private(set) static var window: NSWindow?

    static func show(thanked: [Acknowledgement] = AboutWindow.thanked) {
        let existing = window ?? make(thanked: thanked)
        window = existing
        if !existing.isVisible { existing.center() }
        existing.makeKeyAndOrderFront(nil)
    }

    private static func make(thanked: [Acknowledgement]) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.title = AboutPanel.acknowledgementsTitle
        window.contentView = NSHostingView(rootView: AcknowledgementsView(thanked: thanked))
        window.setContentSize(size)
        window.contentMinSize = minimum
        WindowRoles.mark(window, as: .reading)
        return window
    }
}
