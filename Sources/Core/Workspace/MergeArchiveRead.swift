import Foundation

public enum MergeArchiveRead {
    public static func note(
        _ pullRequest: PullRequest,
        workspaceID: WorkspaceID,
        workspaceBranch: String,
        isEnabled: Bool,
        isAgentMidTurn: Bool,
        isCommandRunning: Bool = false,
        store: Store
    ) async throws -> MergeArchiveDecision {
        let seenOpen = try await store.pullRequestSeenOpen(workspaceID: workspaceID)
        if let number = MergeArchivePolicy.seenOpenToRecord(pullRequest, recorded: seenOpen) {
            try await store.recordPullRequestSeenOpen(number, workspaceID: workspaceID)
            return .leave
        }
        let decision = MergeArchivePolicy.decide(
            isEnabled: isEnabled,
            seenOpen: seenOpen,
            pullRequest: pullRequest,
            workspaceBranch: workspaceBranch,
            isAgentMidTurn: isAgentMidTurn,
            isCommandRunning: isCommandRunning
        )
        switch decision {
        case .leave, .archiveAfterTurn, .waitForCommand:
            return decision
        case .forget:
            try await store.recordPullRequestSeenOpen(nil, workspaceID: workspaceID)
            return .forget
        case .archiveNow:
            let taken = try await store.takePullRequestSeenOpen(pullRequest.number, workspaceID: workspaceID)
            return taken ? .archiveNow : .leave
        }
    }
}
