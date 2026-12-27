import Foundation

public struct WorktreeBranchWork: Sendable, Equatable {
    public private(set) var branches: Set<String> = []
    public private(set) var commits: Set<String> = []

    public init(branches: Set<String> = [], commits: Set<String> = []) {
        self.branches = branches
        self.commits = commits
    }

    static let reflogFormat = "--format=%H%x09%gs"

    public static func parse(reflog: String, currentBranch: String?) -> WorktreeBranchWork {
        var work = WorktreeBranchWork()
        var branch: String?
        var hasWork = false
        for line in reflog.split(whereSeparator: \.isNewline).reversed() {
            let parts = line.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2 else { continue }
            let (commit, subject) = (parts[0], parts[1])
            switch movement(in: subject) {
            case .checkout(let from, let to):
                if hasWork { work.branches.insert(from) }
                branch = to
                hasWork = work.commits.contains(commit)
            case .rename(let old, let new):
                if work.branches.remove(old) != nil { work.branches.insert(new) }
                if branch == nil || branch == old { branch = new }
            case .commit:
                work.commits.insert(commit)
                hasWork = true
            case nil:
                continue
            }
        }
        if hasWork, let last = branch ?? currentBranch { work.branches.insert(last) }
        return work
    }

    public func made(_ commit: String?) -> Bool {
        guard let commit = commit?.lowercased(), commit.count >= Self.shortestCommit else { return false }
        return commits.contains(commit) || commits.contains { $0.hasPrefix(commit) }
    }

    static let shortestCommit = 12

    private enum Movement {
        case checkout(from: String, to: String)
        case rename(from: String, to: String)
        case commit
    }

    private static func movement(in subject: String) -> Movement? {
        if let (from, to) = names(in: subject, after: "checkout: moving from ") {
            return .checkout(from: from, to: to)
        }
        if let (from, to) = names(in: subject, after: "Branch: renamed ") {
            return .rename(from: shortName(from), to: shortName(to))
        }
        return makesCommit(subject) ? .commit : nil
    }

    private static let rebasedSteps = ["(pick)", "(reword)", "(edit)", "(squash)", "(fixup)", "(continue)"]

    static func makesCommit(_ subject: String) -> Bool {
        guard let colon = subject.range(of: ": ") else { return false }
        let action = subject[..<colon.lowerBound]
        let verb = action.prefix { $0 != " " }
        switch verb {
        case "commit", "cherry-pick", "revert", "am": return true
        case "merge": return subject[colon.upperBound...].hasPrefix("Merge made")
        case "pull":
            return subject[colon.upperBound...].hasPrefix("Merge made") || rebasedSteps.contains(where: action.hasSuffix)
        case "rebase": return rebasedSteps.contains(where: action.hasSuffix)
        default: return false
        }
    }

    private static func names(in subject: String, after prefix: String) -> (from: String, to: String)? {
        guard subject.hasPrefix(prefix) else { return nil }
        let parts = subject.dropFirst(prefix.count).components(separatedBy: " to ")
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return (parts[0], parts[1])
    }

    private static func shortName(_ ref: String) -> String {
        let prefix = "refs/heads/"
        return ref.hasPrefix(prefix) ? String(ref.dropFirst(prefix.count)) : ref
    }
}
