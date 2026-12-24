import Foundation

public struct WorkspaceStartHold: Equatable, Sendable {
    public private(set) var ids: Set<WorkspaceID> = []

    public init() {}

    public func contains(_ id: WorkspaceID) -> Bool {
        ids.contains(id)
    }

    public mutating func begin(_ id: WorkspaceID) {
        ids.insert(id)
    }

    public mutating func release(_ id: WorkspaceID) {
        ids.remove(id)
    }

    public mutating func settle(running: Set<WorkspaceID>) {
        ids.subtract(running)
    }
}
