import Foundation

public struct OpenPullRequest: Sendable, Hashable {
    public let number: Int
    public let branch: String
    public let headCommit: String?
    public let forkRepository: String?

    public init(number: Int, branch: String, headCommit: String? = nil, forkRepository: String? = nil) {
        self.number = number
        self.branch = branch
        self.headCommit = headCommit
        self.forkRepository = forkRepository
    }
}

public enum WorktreePullRequests {
    public static func opened(
        _ open: [OpenPullRequest],
        work: WorktreeBranchWork,
        ownBranch: String,
        isOwnBranchWorkedOn: Bool,
        baseBranch: String,
        ownForks: Set<String> = []
    ) -> [OpenPullRequest] {
        open.filter { pullRequest in
            let head = pullRequest.branch
            if head != ownBranch, head == baseBranch || MergeArchivePolicy.isLongLived(head) { return false }
            if work.made(pullRequest.headCommit) { return true }
            if let fork = pullRequest.forkRepository, !ownForks.contains(fork) { return false }
            return work.branches.contains(head) || (head == ownBranch && isOwnBranchWorkedOn)
        }
    }

    static func opened(
        _ open: [OpenPullRequest], by workspace: Workspace, repoPath: String, ownForks: Set<String>
    ) async -> [OpenPullRequest]? {
        guard !open.isEmpty else { return [] }
        let current = try? await Git.currentBranch(of: workspace.path)
        let isOnDisk = FileManager.default.fileExists(atPath: workspace.path)
        guard let log = await isOnDisk ? reflog("HEAD", in: workspace.path) : "" else { return nil }
        let work = WorktreeBranchWork.parse(reflog: log, currentBranch: current)
        let ownLog = await reflog("refs/heads/\(workspace.branch)", in: repoPath).flatMap { $0.isEmpty ? nil : $0 }
        return opened(
            open, work: work, ownBranch: workspace.branch,
            isOwnBranchWorkedOn: ownLog.map(recordsWork) ?? true,
            baseBranch: workspace.baseBranch, ownForks: ownForks
        )
    }

    static func recordsWork(_ reflog: String) -> Bool {
        !WorktreeBranchWork.parse(reflog: reflog, currentBranch: nil).commits.isEmpty
    }

    private static func reflog(_ ref: String, in directory: String) async -> String? {
        let arguments = ["reflog", "show", WorktreeBranchWork.reflogFormat, ref, "--"]
        guard let result = try? await Git.run(arguments, in: directory, timeout: .seconds(20)),
              result.ok else { return nil }
        return result.stdout
    }
}
