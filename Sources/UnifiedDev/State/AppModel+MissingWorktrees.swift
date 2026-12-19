import Core
import Foundation

extension AppModel {
    func noteMissingWorktrees(exempt: Set<WorkspaceID>) async {
        let snapshot = workspaces
        let present = await Self.foldersOnDisk(snapshot.map(\.path))
        let missing = missingWorktrees.newlyMissing(among: snapshot, exempt: exempt) { present.contains($0) }
        for workspace in missing {
            Log.archive.error("the folder of \(workspace.name, privacy: .public) is gone")
        }
        if missingWorktreeIDs != missingWorktrees.absent { missingWorktreeIDs = missingWorktrees.absent }
        if let notice = missingWorktrees.noticeToShow(slotIsFree: notice == nil) { self.notice = notice }
    }

    func worktreeIsMissing(_ workspace: Workspace) -> Bool {
        missingWorktreeIDs.contains(workspace.id) || !FileManager.default.fileExists(atPath: workspace.path)
    }

    func recreateFolder(of workspace: Workspace) async -> Bool {
        guard !FileManager.default.fileExists(atPath: workspace.path) else { return true }
        guard !isArchiving(workspace.id) else { return false }
        guard await restore(workspace, recreating: true) else { return false }
        missingWorktreeIDs.remove(workspace.id)
        await resendMessagesAwaitingFolder(of: workspace)
        return true
    }

    private func resendMessagesAwaitingFolder(of workspace: Workspace) async {
        let chats = workspaceModels[workspace.id]?.openTranscripts ?? []
        for transcript in chats where MissingWorktreeLaunch.awaitsFolder(
            lastRowKind: transcript.rows.last?.kind, payload: transcript.rows.last?.payload, folder: workspace.path
        ) {
            await transcript.retryPending()
        }
    }

    private nonisolated static func foldersOnDisk(_ paths: [String]) async -> Set<String> {
        Set(paths.filter { FileManager.default.fileExists(atPath: $0) })
    }
}
