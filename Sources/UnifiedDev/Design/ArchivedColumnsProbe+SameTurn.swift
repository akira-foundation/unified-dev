import AppKit
import Core

#if DEBUG
extension ArchivedColumnsProbe {
    static func sameTurnFailure(
        app: AppModel, window: NSWindow, archived: Workspace, live: Workspace, sidebar: Bool
    ) async -> String? {
        defer { app.isSidebarHidden = true }
        app.isSidebarHidden = true
        app.selection = .workspace(live.id)
        guard await settles(window, sidebar: false, inspector: true, archiveView: false) else {
            return "a live workspace with the sidebar hidden was not drawn"
        }
        let rounds = 12
        for round in 1...rounds {
            NotificationCenter.default.post(name: .unifieddevToggleSidebar, object: nil)
            app.openArchived(archived)
            guard await settles(window, sidebar: sidebar, inspector: false, archiveView: true) else {
                return "an archived workspace opened as the sidebar came back was not drawn, in round \(round) of \(rounds)"
            }

            NotificationCenter.default.post(name: .unifieddevToggleSidebar, object: nil)
            app.selection = .workspace(live.id)
            guard await settles(window, sidebar: false, inspector: true, archiveView: false) else {
                return "a live workspace opened as the sidebar was hidden was not drawn, in round \(round) of \(rounds)"
            }
        }
        return nil
    }

    private static func settles(
        _ window: NSWindow, sidebar: Bool, inspector: Bool, archiveView: Bool
    ) async -> Bool {
        for _ in 0..<15 {
            try? await Task.sleep(for: .milliseconds(100))
            guard let split = window.contentView?.mainSplitView()?.delegate as? NSSplitViewController,
                  split.splitViewItems.count == 3 else { continue }
            if split.splitViewItems[0].isCollapsed != sidebar,
               split.splitViewItems[2].isCollapsed != inspector,
               identifiers(in: window.contentView).contains(ArchivedWorkspaceView.identifier) == archiveView {
                return true
            }
        }
        return false
    }
}
#endif
