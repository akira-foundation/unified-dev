import Foundation

public struct OpenPullRequestPollSchedule: Sendable {
    public struct Row: Sendable, Equatable {
        public let repo: RepoID
        public let isWorthAsking: Bool
        public let isHeld: Bool

        public init(repo: RepoID, isWorthAsking: Bool, isHeld: Bool) {
            self.repo = repo
            self.isWorthAsking = isWorthAsking
            self.isHeld = isHeld
        }
    }

    private struct Reading: Hashable, Sendable {
        let workspace: WorkspaceID
        let number: Int
        let state: String
    }

    public static let heldInterval: TimeInterval = 120
    public static let interval: TimeInterval = 300

    private var asked: [RepoID: Date] = [:]
    private var hurried: Set<RepoID> = []
    private var readings: Set<Reading> = []

    public init() {}

    public mutating func note(_ pullRequest: PullRequest, of workspace: WorkspaceID, in repo: RepoID, open: [Int]) {
        guard pullRequest.isOpen != open.contains(pullRequest.number) else { return }
        let reading = Reading(workspace: workspace, number: pullRequest.number, state: pullRequest.state.uppercased())
        if readings.insert(reading).inserted { hurried.insert(repo) }
    }

    public mutating func due(rows: [Row], now: Date) -> RepoID? {
        let worthAsking = rows.filter { $0.isWorthAsking || $0.isHeld }
        let held = Set(worthAsking.filter(\.isHeld).map(\.repo))
        let listed = Set(worthAsking.map(\.repo))
        asked = asked.filter { listed.contains($0.key) }
        let waiting = listed.filter { repo in
            guard let last = asked[repo], !hurried.contains(repo) else { return true }
            return now.timeIntervalSince(last) >= (held.contains(repo) ? Self.heldInterval : Self.interval)
        }
        let next = waiting.min { first, second in
            let (one, other) = (rank(first), rank(second))
            return one == other ? first.rawValue < second.rawValue : one < other
        }
        if let next {
            asked[next] = now
            hurried.remove(next)
        }
        return next
    }

    private func rank(_ repo: RepoID) -> Date {
        hurried.contains(repo) ? .distantPast : asked[repo] ?? .distantPast
    }
}
