import Foundation
import Core

extension AppModel {
    func forgetWorkspaceDefaults(_ id: WorkspaceID, sessions: [SessionID]) {
        let removed = WorkspaceDefaults.forget(id, sessions: sessions, in: .standard)
        CenterTabStore.shared.forget(id)
        WorkspaceTabsStore.shared.forget(id, removedKeys: removed)
        TerminalSplitStore.shared.forget(removedKeys: removed)
    }

    func forgetDefaults(ofGone ids: [WorkspaceID], sessions: [WorkspaceID: [SessionID]], in store: Store) async {
        for id in await WorkspaceDefaults.gone(ids, from: store) {
            let open = workspaceModels[id]?.sessions.map(\.id) ?? []
            forgetWorkspaceDefaults(id, sessions: open + (sessions[id] ?? []))
        }
    }

    func sweepWorkspaceDefaults(in store: Store) async {
        let defaults = UserDefaults.standard
        let keys = DefaultsSnapshot.own(defaults, name: Bundle.main.bundleIdentifier).keys
        guard let rows = try? await store.workspaces(includeArchived: true),
              WorkspaceDefaults.maySweep(
                databasePath: store.path, ownDirectory: Store.defaultDirectory, workspaces: rows
              ) else { return }
        let existing = WorkspaceDefaults.existing(rows)
        let swept = WorkspaceDefaults.sweep(keeping: existing, keys: keys, in: defaults)
        guard !swept.isEmpty else { return }
        Log.launch.info("dropped the tab state of \(swept.count, privacy: .public) workspaces that are gone")
    }
}
