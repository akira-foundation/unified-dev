import Foundation

public enum MergeArchiveDecision: Sendable, Equatable {
    case archiveNow
    case archiveAfterTurn
    case waitForCommand
    case forget
    case leave
}

public enum MergeArchivePolicy {
    public static func seenOpenToRecord(_ pullRequest: PullRequest, recorded: Int?) -> Int? {
        guard pullRequest.isOpen, pullRequest.number > 0, pullRequest.number != recorded else { return nil }
        return pullRequest.number
    }

    public static func decide(
        isEnabled: Bool,
        seenOpen: Int?,
        pullRequest: PullRequest,
        workspaceBranch: String,
        isAgentMidTurn: Bool,
        isCommandRunning: Bool = false
    ) -> MergeArchiveDecision {
        guard pullRequest.isMerged, pullRequest.number == seenOpen else { return .leave }
        guard isEnabled, mergesOwnBranch(pullRequest, workspaceBranch: workspaceBranch) else { return .forget }
        guard !isAgentMidTurn else { return .archiveAfterTurn }
        return isCommandRunning ? .waitForCommand : .archiveNow
    }

    public static func mergesOwnBranch(_ pullRequest: PullRequest, workspaceBranch: String) -> Bool {
        let own = workspaceBranch.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = pullRequest.branch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !own.isEmpty, !head.isEmpty, !isLongLived(own) else { return false }
        guard head != own else { return true }
        guard pullRequest.isFromFork == true, let owner = pullRequest.author, !owner.isEmpty else { return false }
        return own == "\(owner)-\(head)"
    }

    public static func isLongLived(_ branch: String) -> Bool {
        ["main", "master", "develop"].contains(branch) || branch.hasPrefix("release/")
    }
}
