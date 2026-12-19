import Foundation

public enum MissingWorktreeLaunch {
    public static func refusal(cwd: String, inWorkspace: Bool, exists: (String) -> Bool) -> AgentError? {
        guard inWorkspace, !exists(cwd) else { return nil }
        return .worktreeMissing(path: cwd)
    }
}
