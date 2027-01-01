import Foundation

public struct MergeArchiveWaits: Sendable, Equatable {
    public enum Settlement: Sendable, Equatable {
        case notWaiting
        case keepWaiting
        case archive(pullRequest: Int)
        case dropStopped
        case dropMoved
    }

    public static let recheckInterval = Duration.seconds(15)

    public private(set) var pullRequests: [WorkspaceID: Int] = [:]
    public private(set) var recheckedIDs: Set<WorkspaceID> = []
    public private(set) var mergedHeads: [WorkspaceID: String] = [:]
    public private(set) var ownBranches: [WorkspaceID: String] = [:]
    private var announcedIDs: Set<WorkspaceID> = []
    private var textAnnouncedIDs: Set<WorkspaceID> = []

    public init() {}

    public var ids: Set<WorkspaceID> { Set(pullRequests.keys) }

    public mutating func wait(for id: WorkspaceID, pullRequest: Int) {
        pullRequests[id] = pullRequest
    }

    public mutating func forget(_ id: WorkspaceID) {
        pullRequests[id] = nil
        mergedHeads[id] = nil
        ownBranches[id] = nil
        recheckedIDs.remove(id)
        announcedIDs.remove(id)
        textAnnouncedIDs.remove(id)
    }

    public mutating func announceUnsavedText(in id: WorkspaceID) -> Bool {
        textAnnouncedIDs.insert(id).inserted
    }

    public mutating func noteUnsavedText(_ files: [String], in id: WorkspaceID) {
        if files.isEmpty { textAnnouncedIDs.remove(id) }
    }

    @discardableResult
    public mutating func record(
        _ decision: MergeArchiveDecision,
        for id: WorkspaceID,
        pullRequest: Int,
        mergedHead: String? = nil,
        ownBranch: String? = nil
    ) -> Bool {
        if decision == .archiveAfterTurn || decision == .waitForCommand {
            mergedHeads[id] = mergedHead
            ownBranches[id] = ownBranch
        }
        switch decision {
        case .archiveAfterTurn:
            wait(for: id, pullRequest: pullRequest)
            return false
        case .waitForCommand:
            wait(for: id, pullRequest: pullRequest)
            recheckedIDs.insert(id)
            return announcedIDs.insert(id).inserted
        case .archiveNow, .forget:
            forget(id)
            return false
        case .leave:
            return false
        }
    }

    public mutating func settle(
        _ id: WorkspaceID, isAgentMidTurn: Bool, isCommandRunning: Bool, wasStopped: Bool, ownBranch: String? = nil
    ) -> Settlement {
        guard let pullRequest = pullRequests[id] else { return .notWaiting }
        if let waitedOn = ownBranches[id], let ownBranch, waitedOn != ownBranch {
            forget(id)
            return .dropMoved
        }
        if wasStopped {
            forget(id)
            return .dropStopped
        }
        guard !isAgentMidTurn else { return .keepWaiting }
        guard !isCommandRunning else {
            recheckedIDs.insert(id)
            return .keepWaiting
        }
        forget(id)
        return .archive(pullRequest: pullRequest)
    }
}
