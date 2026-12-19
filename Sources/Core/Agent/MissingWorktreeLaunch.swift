import Foundation

public enum MissingWorktreeLaunch {
    public static func refusal(cwd: String, inWorkspace: Bool, exists: (String) -> Bool) -> AgentError? {
        guard inWorkspace, !exists(cwd) else { return nil }
        return .worktreeMissing(path: cwd)
    }

    public static func row(_ exit: AgentExit, folderMissingAt path: String?) -> AgentExit {
        guard let path, case .notStarted(let message) = exit.cause else { return exit }
        return AgentExit(status: exit.status, cause: .worktreeMissing(path: path), detail: message)
    }

    public static func awaitsFolder(lastRowKind: MessageKind?, payload: Data?, folder: String) -> Bool {
        guard lastRowKind == .error, let payload else { return false }
        return row(AgentExit.decode(payload), folderMissingAt: folder).missingWorktreePath != nil
    }
}
