import Foundation

public struct TerminalLaunchWatches: Equatable, Sendable {
    private struct Launch: Equatable, Sendable {
        var pane: String
        var watch = TerminalLaunchWatch()
    }

    private var launches: [WorkspaceID: Launch] = [:]

    public init() {}

    public var panes: Set<String> {
        Set(launches.values.map(\.pane))
    }

    public mutating func watch(_ id: WorkspaceID, launchedIn pane: String) {
        launches[id] = Launch(pane: pane)
    }

    public mutating func takeOver(
        after readings: [String: TerminalLaunchReading], at readAt: ContinuousClock.Instant
    ) -> Set<WorkspaceID> {
        let over = launches.keys.filter { id in
            guard let pane = launches[id]?.pane, let reading = readings[pane] else { return false }
            return launches[id]?.watch.isOver(after: reading, at: readAt) == true
        }
        for id in over { launches[id] = nil }
        return Set(over)
    }
}
