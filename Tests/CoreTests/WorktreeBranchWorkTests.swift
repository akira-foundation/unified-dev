import Testing
import Foundation
@testable import Core

@Suite("Which branches a worktree did work on, read from its reflog")
struct WorktreeBranchWorkTests {
    private func sha(_ letter: Character) -> String { String(repeating: letter, count: 40) }

    private func log(_ oldestFirst: (Character, String)...) -> String {
        oldestFirst.reversed().map { "\(sha($0.0))\t\($0.1)" }.joined(separator: "\n")
    }

    @Test("a branch that was committed on is worked on, and one only visited is not")
    func visitIsNotWork() {
        let work = WorktreeBranchWork.parse(reflog: log(
            ("a", "commit: one"),
            ("b", "checkout: moving from fix/mine to feat/theirs"),
            ("c", "pull: Fast-forward"),
            ("d", "merge origin/main: Fast-forward"),
            ("e", "reset: moving to HEAD~1"),
            ("f", "checkout: moving from feat/theirs to fix/second"),
            ("1", "commit (amend): two")
        ), currentBranch: "fix/second")
        #expect(work.branches == ["fix/mine", "fix/second"])
        #expect(work.commits == [sha("a"), sha("1")])
    }

    @Test("a branch cut from work made here carries it")
    func branchCutFromWork() {
        let work = WorktreeBranchWork.parse(reflog: log(
            ("a", "commit: one"), ("a", "checkout: moving from start to fix/published")
        ), currentBranch: nil)
        #expect(work.branches == ["start", "fix/published"])
    }

    @Test("a renamed branch keeps its work under the new name")
    func renamedBranch() {
        let work = WorktreeBranchWork.parse(reflog: log(
            ("a", "commit: one"),
            ("a", "Branch: renamed refs/heads/start to refs/heads/fix/named")
        ), currentBranch: "fix/named")
        #expect(work.branches == ["fix/named"])
    }

    @Test("a worktree that never changed branch works on the one it has")
    func singleBranch() {
        #expect(WorktreeBranchWork.parse(reflog: log(("a", "commit: one")), currentBranch: "start").branches == ["start"])
        #expect(WorktreeBranchWork.parse(reflog: "", currentBranch: "start") == WorktreeBranchWork())
    }

    @Test("only the entries that write a commit count", arguments: [
        ("commit: x", true), ("commit (initial): x", true), ("cherry-pick: x", true), ("revert: x", true),
        ("am: x", true), ("rebase (pick): x", true), ("rebase -i (squash): x", true),
        ("merge main: Merge made by the 'ort' strategy.", true), ("pull origin main: Merge made by the 'ort' strategy.", true),
        ("pull --rebase origin main (pick): x", true),
        ("rebase (start): checkout origin/main", false), ("rebase (finish): returning to refs/heads/x", false),
        ("pull --rebase (start): checkout abc", false), ("merge main: Fast-forward", false),
        ("reset: moving to HEAD", false), ("checkout: moving from a to b", false), ("", false)
    ])
    func whatWrites(subject: String, writes: Bool) {
        #expect(WorktreeBranchWork.makesCommit(subject) == writes)
    }

    @Test("a shortened commit matches the one it shortens, and nothing too short does")
    func shortCommits() {
        let work = WorktreeBranchWork(commits: [sha("a")])
        #expect(work.made(sha("a")))
        #expect(work.made(String(repeating: "a", count: 12)))
        #expect(!work.made("aaaa"))
        #expect(!work.made(sha("b")))
        #expect(!work.made(nil))
    }
}

@Suite("Which open pull requests came out of a worktree")
struct WorktreePullRequestsTests {
    private let made = String(repeating: "a", count: 40)
    private let other = String(repeating: "b", count: 40)

    private func numbers(
        _ open: [OpenPullRequest], branches: Set<String> = [], ownBranch: String = "fix/own",
        isOwnWorkedOn: Bool = true, base: String = "develop", forks: Set<String> = []
    ) -> [Int] {
        WorktreePullRequests.opened(
            open, work: WorktreeBranchWork(branches: branches, commits: [made]), ownBranch: ownBranch,
            isOwnBranchWorkedOn: isOwnWorkedOn, baseBranch: base, ownForks: forks
        ).map(\.number)
    }

    @Test("a branch worked on here, a commit made here and the workspace's own branch count")
    func ours() {
        #expect(numbers([
            OpenPullRequest(number: 1, branch: "fix/side", headCommit: other),
            OpenPullRequest(number: 2, branch: "pushed/under-another-name", headCommit: made),
            OpenPullRequest(number: 3, branch: "fix/own", headCommit: other),
        ], branches: ["fix/side"]) == [1, 2, 3])
    }

    @Test("somebody else's pull request does not count, checked out for review or not")
    func theirs() {
        let review = OpenPullRequest(number: 4, branch: "feat/theirs", headCommit: other)
        #expect(numbers([review]).isEmpty)
        #expect(numbers([review], ownBranch: "feat/theirs", isOwnWorkedOn: false).isEmpty)
    }

    @Test("the base branch and the long lived ones do not count, even with a commit made here")
    func baseBranch() {
        #expect(numbers([
            OpenPullRequest(number: 5, branch: "feat/base", headCommit: made),
            OpenPullRequest(number: 6, branch: "develop", headCommit: made),
            OpenPullRequest(number: 7, branch: "release/1.3.4", headCommit: made),
        ], branches: ["feat/base", "develop", "release/1.3.4"], base: "feat/base").isEmpty)
    }

    @Test("a workspace whose own branch is long lived is held by that branch's pull request")
    func ownLongLivedBranch() {
        let release = OpenPullRequest(number: 9, branch: "release/1.3.4", headCommit: other)
        #expect(numbers([release], ownBranch: "release/1.3.4", base: "main") == [9])
    }

    @Test("a fork's branch of the same name counts only when the fork is ours")
    func forks() {
        let fork = OpenPullRequest(number: 8, branch: "fix/own", headCommit: other, forkRepository: "alice/app")
        #expect(numbers([fork], branches: ["fix/own"]).isEmpty)
        #expect(numbers([fork], branches: ["fix/own"], forks: ["alice/app"]) == [8])
    }
}
