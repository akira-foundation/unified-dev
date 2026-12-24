import Foundation

extension PullRequestProvenance {
    public struct Reading: Sendable, Equatable {
        public let provenance: PullRequestProvenance
        public let ledger: TranscriptToolLedger
    }

    public static func read(
        pullRequest: PullRequest, workspace: Workspace, store: Store, after ledger: TranscriptToolLedger
    ) async throws -> Reading {
        let ledger = try await catchUp(ledger, workspace: workspace, store: store)
        let chats = try await store.sessionsIncludingArchived(workspaceID: workspace.id).map { session in
            Chat(session: session, handoffs: ledger.handoffs(in: session.id))
        }
        let lastCommitAt = await Git.lastCommitDate(of: workspace.path, pullRequestHead: pullRequest.headCommit)
        let provenance = build(
            pullRequestURL: pullRequest.url, workspaceName: workspace.name,
            chats: chats, calls: ledger.recorded, lastCommitAt: lastCommitAt
        )
        return Reading(provenance: provenance, ledger: ledger)
    }

    static func catchUp(
        _ earlier: TranscriptToolLedger, workspace: Workspace, store: Store
    ) async throws -> TranscriptToolLedger {
        let stillThere = try await store.existingMessageIDs(earlier.keptMessageIDs)
        var ledger = stillThere == earlier.keptMessageIDs ? earlier : TranscriptToolLedger()
        ledger.ingest(try await store.toolUseAndHandoffMessages(workspaceID: workspace.id, afterID: ledger.lastMessageID))
        for (session, toolUseIDs) in ledger.awaitingResults {
            ledger.ingest(try await store.toolResults(sessionID: session, toolUseIDs: toolUseIDs))
        }
        return ledger
    }
}
