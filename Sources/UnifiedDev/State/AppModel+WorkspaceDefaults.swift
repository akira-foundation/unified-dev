import Foundation
import Core

extension AppModel {
    func forgetWorkspaceDefaults(_ id: WorkspaceID, sessions: [SessionID]) {
        let removed = WorkspaceDefaults.forget(id, sessions: sessions, in: .standard)
        CenterTabStore.shared.forget(id)
        WorkspaceTabsStore.shared.forget(id, removedKeys: removed)
        TerminalSplitStore.shared.forget(removedKeys: removed)
    }

    func sweepWorkspaceDefaults(in store: Store) async {
        guard let rows = try? await store.workspaces(includeArchived: true),
              WorkspaceDefaults.maySweep(
                databasePath: store.path, ownDirectory: Store.defaultDirectory, workspaces: rows
              ) else { return }
        let live = WorkspaceDefaults.live(rows)
        let defaults = UserDefaults.standard
        let keys = DefaultsSnapshot.own(defaults, name: Bundle.main.bundleIdentifier).keys
        let swept = WorkspaceDefaults.sweep(keeping: live, keys: keys, in: defaults)
        guard !swept.isEmpty else { return }
        Log.launch.info("dropped the tab state of \(swept.count, privacy: .public) workspaces that are gone")
    }
}
