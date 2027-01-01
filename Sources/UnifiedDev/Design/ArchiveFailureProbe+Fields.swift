import AppKit
import Core

#if DEBUG
extension ArchiveFailureProbe {
    static func checkAddressField(app: AppModel, store: Store, root: URL, window: NSWindow) async throws -> [String] {
        let repo = try await makeProject(
            named: "Estuary", archiving: "sleep 3; echo notes > left-by-the-script.txt", store: store, root: root
        )
        let workspace = try await ArchivedColumnsProbe.worktree(
            "Estuary", branch: "estuary", in: repo, at: root, store: store
        )
        await app.reload()
        app.selection = .workspace(workspace.id)
        guard let model = await appearing({ app.existingModel(for: workspace.id) }) else {
            harness.fail("no model for the browser pane")
        }
        NewPane.open(.browser, in: model) { WorkspaceTabsStore.shared.select($0, in: model) }
        guard let field = await appearing({ addressField(in: window.contentView) }) else {
            return ["the browser pane has no address field"]
        }
        let typed = "harbour.example"
        guard window.makeFirstResponder(field), let editor = field.currentEditor() as? NSTextView else {
            return ["the address field could not take the keyboard"]
        }
        editor.insertText(typed, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))

        var failures: [String] = []
        for (attempt, cursor) in [
            ("first", NSRange(location: 7, length: 0)), ("second", NSRange(location: 2, length: 5)),
        ] {
            field.currentEditor()?.selectedRange = cursor
            guard await refuse(workspace, in: app, whileHeld: {
                if !(window.firstResponder is ArchiveInteractionShield.Shield) {
                    failures.append("the address field kept the keyboard during the \(attempt) archive")
                }
                if field.isEnabled { failures.append("the address field stayed enabled during the \(attempt) archive") }
            }) else { return failures + ["the \(attempt) archive with the address field was never asked about"] }
            if field.currentEditor() == nil || field.currentEditor() !== window.firstResponder {
                failures.append("the \(attempt) refused archive left the keyboard with "
                    + "\(String(describing: window.firstResponder)), not with the address field")
            }
            if field.currentEditor()?.selectedRange != cursor {
                failures.append("the \(attempt) refused archive moved the cursor of the address field")
            }
            if field.stringValue != typed { failures.append("the \(attempt) refused archive changed the typed address") }
            try? FileManager.default.removeItem(
                at: URL(filePath: workspace.path).appendingPathComponent("left-by-the-script.txt")
            )
        }

        let elsewhere = NSTextField(string: "Somewhere else")
        window.contentView?.addSubview(elsewhere)
        defer { elsewhere.removeFromSuperview() }
        window.makeFirstResponder(field)
        guard await refuse(workspace, in: app, whileHeld: {
            if !window.makeFirstResponder(elsewhere) { failures.append("the newer field could not take the keyboard") }
        }) else {
            return failures + ["the archive left for another field was never asked about"]
        }
        if elsewhere.currentEditor() == nil { failures.append("the refused archive took the keyboard from a newer field") }
        return failures
    }

    private static func appearing<Found>(_ find: () -> Found?) async -> Found? {
        for _ in 0..<50 {
            if let found = find() {
                try? await Task.sleep(for: .milliseconds(500))
                return found
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return nil
    }

    private static func refuse(_ workspace: Workspace, in app: AppModel, whileHeld look: () -> Void) async -> Bool {
        let archiving = Task { await app.archive(workspace, deleteBranch: false) }
        for _ in 0..<300 where !app.isArchiving(workspace.id) { try? await Task.sleep(for: .milliseconds(10)) }
        try? await Task.sleep(for: .milliseconds(400))
        guard app.isArchiving(workspace.id) else { return false }
        look()
        _ = await archiving.value
        guard app.pendingArchive != nil else { return false }
        app.cancelPendingArchive()
        try? await Task.sleep(for: .milliseconds(600))
        return true
    }

    private static func addressField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable,
           (field.placeholderString ?? field.placeholderAttributedString?.string) == "Address" { return field }
        return view.subviews.lazy.compactMap { addressField(in: $0) }.first
    }
}
#endif
