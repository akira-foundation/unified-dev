import Foundation

public enum MissingWorktreeLaunch {
    static let missingFileComplaint = "no such file"

    public struct ResendCandidate: Sendable, Equatable {
        public var id: SessionID
        public var heldByOwner: Bool
        public var lastRowKind: MessageKind?
        public var lastRowPayload: Data?
        public var firstWaiting: Delivery.State?

        public init(
            id: SessionID, heldByOwner: Bool, lastRowKind: MessageKind?, lastRowPayload: Data?,
            firstWaiting: Delivery.State?
        ) {
            self.id = id
            self.heldByOwner = heldByOwner
            self.lastRowKind = lastRowKind
            self.lastRowPayload = lastRowPayload
            self.firstWaiting = firstWaiting
        }
    }

    public static func refusal(cwd: String, inWorkspace: Bool, exists: (String) -> Bool) -> AgentError? {
        guard inWorkspace, !exists(cwd) else { return nil }
        return .worktreeMissing(path: cwd)
    }

    public static func folderForRows(hasErrorRow: Bool, workspacePath: String?, isMissing: () -> Bool) -> String? {
        guard hasErrorRow, let workspacePath, isMissing() else { return nil }
        return workspacePath
    }

    public static func row(_ exit: AgentExit, folderMissingAt path: String?) -> AgentExit {
        switch exit.cause {
        case .worktreeMissing(let recorded):
            guard path == nil else { return exit }
            return AgentExit(
                status: exit.status,
                cause: .notStarted(wasMissingMessage(path: recorded)),
                detail: recorded
            )
        case .notStarted(let message):
            guard let path, blamesTheFolder(message, path: path) else { return exit }
            return AgentExit(status: exit.status, cause: .worktreeMissing(path: path), detail: message)
        default:
            return exit
        }
    }

    public static func chatsToResend(
        _ chats: [ResendCandidate], askedFrom: SessionID?, recreatedFolder folder: String?
    ) -> [SessionID] {
        var seen: Set<SessionID> = []
        return chats.filter { chat in
            guard seen.insert(chat.id).inserted, chat.firstWaiting == .pending, !chat.heldByOwner else { return false }
            if chat.id == askedFrom { return true }
            guard let folder, chat.lastRowKind == .error, let payload = chat.lastRowPayload else { return false }
            return row(AgentExit.decode(payload), folderMissingAt: folder).missingWorktreePath != nil
        }.map(\.id)
    }

    static func wasMissingMessage(path: String) -> String {
        "The worktree folder was not on disk when this message was sent: \(path)"
    }

    static func blamesTheFolder(_ message: String, path: String) -> Bool {
        message.contains(path) || message.localizedCaseInsensitiveContains(missingFileComplaint)
    }
}
