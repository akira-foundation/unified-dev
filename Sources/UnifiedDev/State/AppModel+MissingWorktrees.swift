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

    @discardableResult
    func recreateFolder(of workspace: Workspace, askedFrom chat: TranscriptModel? = nil) async -> Bool {
        let wasMissing = !FileManager.default.fileExists(atPath: workspace.path)
        if wasMissing {
            guard !isArchiving(workspace.id) else { return false }
            guard await restore(workspace, recreating: true, askedFrom: chat) else { return false }
            missingWorktreeIDs.remove(workspace.id)
        }
        await resendMessagesAwaitingFolder(of: workspace, askedFrom: chat, recreated: wasMissing)
        return true
    }

    private func resendMessagesAwaitingFolder(
        of workspace: Workspace, askedFrom chat: TranscriptModel?, recreated: Bool
    ) async {
        var chats = workspaceModels[workspace.id]?.openTranscripts ?? []
        if let chat, !chats.contains(where: { $0.session.id == chat.session.id }) { chats.append(chat) }
        let candidates = chats.map { transcript in
            MissingWorktreeLaunch.ResendCandidate(
                id: transcript.session.id,
                heldByOwner: transcript.isHeldByOwner,
                lastRowKind: transcript.rows.last?.kind,
                lastRowPayload: transcript.rows.last?.payload,
                firstWaiting: Delivery.messages(in: transcript.pendingDeliveries).first?.state
            )
        }
        let resent = Set(MissingWorktreeLaunch.chatsToResend(
            candidates, askedFrom: chat?.session.id, recreatedFolder: recreated ? workspace.path : nil
        ))
        for transcript in chats where resent.contains(transcript.session.id) {
            guard !transcript.isHeldByOwner else { continue }
            await transcript.retryPending()
        }
    }

    private nonisolated static func foldersOnDisk(_ paths: [String]) async -> Set<String> {
        Set(paths.filter { FileManager.default.fileExists(atPath: $0) })
    }
}
