import AppKit
import Core
import SwiftUI

#if DEBUG
@MainActor
enum DiscardAlertPress {
    @Observable
    final class Asked {
        var subject: String? = "Paint.swift"
        var discarded: String?
    }

    private struct Screen: View {
        @Bindable var asked: Asked

        var body: some View {
            Color.clear
                .frame(width: 520, height: 360)
                .discardConfirmation($asked.subject, alert: { .edits(to: $0) }) { asked.discarded = $0 }
        }
    }

    static func failures() async -> [String] {
        let alert = DiscardAlert.edits(to: "Paint.swift")
        var failures: [String] = []
        for action in alert.actions {
            let asked = Asked()
            guard await press(action.label, on: asked) else {
                failures.append("press \(action.label): no such button")
                continue
            }
            let wanted = action.confirms ? "Paint.swift" : nil
            if asked.discarded != wanted {
                failures.append("press \(action.label): discarded \(asked.discarded ?? "nothing")")
            }
            if asked.subject != nil { failures.append("press \(action.label): the question is still open") }
        }
        return failures
    }

    private static func press(_ label: String, on asked: Asked) async -> Bool {
        let window = NSWindow(contentViewController: NSHostingController(rootView: Screen(asked: asked)))
        window.setFrameOrigin(NSPoint(x: -9_000, y: -9_000))
        window.orderFront(nil)
        defer { window.close() }

        var button: NSButton?
        for _ in 0..<60 where button == nil {
            try? await Task.sleep(for: .milliseconds(50))
            button = window.attachedSheet?.contentView
                .map(DiscardAlertProbe.buttons(in:))?
                .first { $0.title == label }
        }
        guard let button else { return false }
        button.performClick(nil)
        for _ in 0..<40 where asked.subject != nil || window.attachedSheet != nil {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return true
    }
}
#endif
