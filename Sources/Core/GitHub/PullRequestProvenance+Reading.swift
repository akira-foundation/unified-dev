import Foundation

extension PullRequestProvenance {
    public static func read(
        pullRequestNumber: Int, workspace: Workspace, store: Store
    ) async throws -> PullRequestProvenance {
        let sessions = try await store.sessionsIncludingArchived(workspaceID: workspace.id)
        var chats: [Chat] = []
        for session in sessions {
            chats.append(Chat(session: session, segments: try await store.segments(sessionID: session.id)))
        }
        let rows = try await store.toolMessages(workspaceID: workspace.id)
        let lastCommitAt = await Git.headCommitDate(of: workspace.path)
        return build(
            pullRequestNumber: pullRequestNumber, workspaceName: workspace.name,
            chats: chats, toolRows: rows, lastCommitAt: lastCommitAt
        )
    }
}
