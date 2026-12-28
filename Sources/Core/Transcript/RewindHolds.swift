import Foundation

public struct RewindHolds: Sendable, Equatable {
    public static let blockedSentence =
        "Resolve the interrupted rewind in its conversation before sending more messages."

    private var working: Set<WorkspaceID> = []
    private var unresolved: [WorkspaceID: CheckpointRewind] = [:]
    private var settled: Set<UUID> = []
    private var waiting: [WorkspaceID: [SessionID]] = [:]

    public init() {}

    public func holds(_ workspaceID: WorkspaceID) -> Bool {
        isWorking(in: workspaceID) || unresolved[workspaceID] != nil
    }

    public func isWorking(in workspaceID: WorkspaceID) -> Bool { working.contains(workspaceID) }

    public func blockingChat(for sessionID: SessionID, in workspaceID: WorkspaceID) -> SessionID? {
        guard !isWorking(in: workspaceID), let owner = unresolved[workspaceID]?.checkpoint.sessionID,
              owner != sessionID else { return nil }
        return owner
    }

    public mutating func begin(_ workspaceID: WorkspaceID) { working.insert(workspaceID) }

    @discardableResult
    public mutating func end(_ workspaceID: WorkspaceID) -> [SessionID] {
        working.remove(workspaceID)
        return releaseWaiting(in: workspaceID)
    }

    public mutating func releaseWaiting(in workspaceID: WorkspaceID) -> [SessionID] {
        guard !holds(workspaceID) else { return [] }
        return waiting.removeValue(forKey: workspaceID) ?? []
    }

    public mutating func wait(_ sessionID: SessionID, in workspaceID: WorkspaceID, stop: ChatStop = .notStopped) {
        guard holds(workspaceID), !stop.holdsMessages,
              waiting[workspaceID]?.contains(sessionID) != true else { return }
        waiting[workspaceID, default: []].append(sessionID)
    }

    public static func allowsRecovery(over pending: [Delivery]) -> Bool {
        Delivery.messages(in: pending).allSatisfy { $0.state == .pending }
    }

    public mutating func block(_ workspaceID: WorkspaceID, by journal: CheckpointRewind) {
        guard journal.stage != .complete, !settled.contains(journal.token) else { return }
        unresolved[workspaceID] = journal
    }

    public mutating func settle(_ workspaceID: WorkspaceID) {
        guard let journal = unresolved.removeValue(forKey: workspaceID) else { return }
        settled.insert(journal.token)
    }
}
