import Foundation

extension PullRequestProvenance {
    public struct Reading: Sendable, Equatable {
        public let provenance: PullRequestProvenance
        public let ledger: TranscriptToolLedger
    }

    public static func read(
        pullRequest: PullRequest, workspace: Workspace, store: Store, after ledger: TranscriptToolLedger
    ) async throws -> Reading {
        var ledger = ledger
        ledger.ingest(try await store.toolAndHandoffMessages(workspaceID: workspace.id, afterID: ledger.lastMessageID))
        let chats = try await store.sessionsIncludingArchived(workspaceID: workspace.id).map { session in
            Chat(session: session, handoffs: ledger.handoffs(in: session.id))
        }
        let lastCommitAt = await Git.lastCommitDate(of: workspace.path, pullRequestHead: pullRequest.headCommit)
        let provenance = build(
            pullRequestNumber: pullRequest.number, workspaceName: workspace.name,
            chats: chats, calls: ledger.recorded, lastCommitAt: lastCommitAt
        )
        return Reading(provenance: provenance, ledger: ledger)
    }
}
