import Foundation

public struct WorkspacePullRequestRecord: Sendable, Equatable, Codable {
    public struct Merge: Sendable, Equatable, Codable {
        public let number: Int
        public let head: String?
        public let ownBranch: String

        public init(number: Int, head: String?, ownBranch: String) {
            self.number = number
            self.head = head
            self.ownBranch = ownBranch
        }
    }

    public private(set) var open: [Int] = []
    public private(set) var own: [Int] = []
    public private(set) var merge: Merge?

    public init() {}

    public var isEmpty: Bool { self == WorkspacePullRequestRecord() }

    public var isWaitingToArchive: Bool { merge != nil }

    public var hasNothingLeftOpen: Bool { isWaitingToArchive && open.isEmpty }

    public var settledOwn: Int? { own.first { !open.contains($0) } }

    public mutating func adopt(_ found: [OpenPullRequest], ownBranch: String) {
        open = Set(found.map(\.number)).sorted()
        guard !MergeArchivePolicy.isLongLived(ownBranch) else { return }
        own = Set(own + found.filter { $0.branch == ownBranch }.map(\.number)).sorted()
    }

    public mutating func forgetForge() {
        open = []
        own = []
    }

    public mutating func startWaiting(for merge: Merge) {
        self.merge = merge
        own = []
        open.removeAll { $0 == merge.number }
    }

    public mutating func settleOwn(as pullRequest: PullRequest, workspaceBranch: String) -> Merge? {
        guard own.contains(pullRequest.number), !pullRequest.isOpen else { return nil }
        own.removeAll { $0 == pullRequest.number }
        guard pullRequest.isMerged,
              MergeArchivePolicy.mergesOwnBranch(pullRequest, workspaceBranch: workspaceBranch) else { return nil }
        return Merge(number: pullRequest.number, head: pullRequest.headCommit, ownBranch: workspaceBranch)
    }

    public mutating func stopWaiting() {
        merge = nil
        own = []
    }
}

extension Store {
    private static func pullRequestRecordKey(_ id: WorkspaceID) -> String { "workspace.pullRequests.\(id.rawValue)" }

    public func pullRequestRecord(workspaceID: WorkspaceID) throws -> WorkspacePullRequestRecord {
        guard let text = try setting(Self.pullRequestRecordKey(workspaceID)),
              let record = try? JSONDecoder().decode(WorkspacePullRequestRecord.self, from: Data(text.utf8))
        else { return WorkspacePullRequestRecord() }
        return record
    }

    @discardableResult
    public func updatePullRequestRecord<Answer: Sendable>(
        workspaceID: WorkspaceID, _ change: @Sendable (inout WorkspacePullRequestRecord) -> Answer
    ) throws -> Answer? {
        guard try workspace(id: workspaceID)?.state != .archived else { return nil }
        let before = try pullRequestRecord(workspaceID: workspaceID)
        var record = before
        let answer = change(&record)
        guard record != before else { return answer }
        let text = record.isEmpty ? nil : String(decoding: try JSONEncoder().encode(record), as: UTF8.self)
        try setSetting(Self.pullRequestRecordKey(workspaceID), text)
        return answer
    }

    public func forgetPullRequestRecord(workspaceID: WorkspaceID) throws {
        try setSetting(Self.pullRequestRecordKey(workspaceID), nil)
    }

    public func forgetPullRequestsLeftByArchive(workspaceID: WorkspaceID) throws {
        guard try workspace(id: workspaceID)?.state == .archived else { return }
        try recordPullRequestSeenOpen(nil, workspaceID: workspaceID)
        try forgetPullRequestRecord(workspaceID: workspaceID)
    }

    public func startWaitingToArchive(_ merge: WorkspacePullRequestRecord.Merge, workspaceID: WorkspaceID) throws {
        try updatePullRequestRecord(workspaceID: workspaceID) { $0.startWaiting(for: merge) }
        _ = try takePullRequestSeenOpen(merge.number, workspaceID: workspaceID)
    }

    public func stopWaitingToArchive(workspaceID: WorkspaceID) throws {
        try updatePullRequestRecord(workspaceID: workspaceID) { $0.stopWaiting() }
    }
}
