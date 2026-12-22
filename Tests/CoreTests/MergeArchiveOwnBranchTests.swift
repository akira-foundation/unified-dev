import Testing
import Foundation
@testable import Core

@Suite("A merge archives only the workspace whose own branch it merged")
struct MergeArchiveOwnBranchTests {
    private func pullRequest(_ branch: String, isFromFork: Bool? = nil, author: String? = nil) -> PullRequest {
        PullRequest(
            number: 11,
            title: "Archive on merge",
            url: "https://github.com/akira-foundation/unified-dev-swift/pull/11",
            state: "MERGED",
            branch: branch,
            closedAt: Date(),
            author: author,
            isFromFork: isFromFork
        )
    }

    private func decide(_ pullRequest: PullRequest, workspaceBranch: String) -> MergeArchiveDecision {
        MergeArchivePolicy.decide(
            isEnabled: true, seenOpen: 11, pullRequest: pullRequest,
            workspaceBranch: workspaceBranch, isAgentMidTurn: false
        )
    }

    @Test("a release workspace whose side branch merged is not archived")
    func keepsAReleaseWorkspaceWhoseSideBranchMerged() {
        let sideBranch = pullRequest("fix/728-changelog-new-section-on-1.3.2")
        #expect(decide(sideBranch, workspaceBranch: "release/1.3.2") == .forget)
    }

    @Test("the merge of the workspace's own branch archives it")
    func archivesItsOwnBranch() {
        #expect(decide(pullRequest("feat/337-archive-on-merge"), workspaceBranch: "feat/337-archive-on-merge") == .archiveNow)
    }

    @Test("a merge of a branch the workspace was not started on is not archived")
    func keepsAWorkspaceWhoseOtherBranchMerged() {
        #expect(decide(pullRequest("fix/12-checked-out-by-hand"), workspaceBranch: "feat/337-archive-on-merge") == .forget)
    }

    @Test("a workspace on a long lived branch is never archived by its own merge", arguments: [
        "release/1.3.2", "main", "master", "develop"
    ])
    func keepsALongLivedBranch(branch: String) {
        #expect(decide(pullRequest(branch), workspaceBranch: branch) == .forget)
    }

    @Test("only release, main, master and develop count as long lived", arguments: [
        ("release/1.3.3", true), ("main", true), ("master", true), ("develop", true),
        ("fix/766-archive-on-merge", false), ("feature/release", false), ("maintenance", false), ("developer", false)
    ])
    func namesLongLivedBranches(branch: String, isLongLived: Bool) {
        #expect(MergeArchivePolicy.isLongLived(branch) == isLongLived)
    }

    @Test("a fork's pull request checked out under its owner's name archives that workspace")
    func archivesAForkCheckedOutUnderItsOwnersName() {
        let fork = pullRequest("fix/12-x", isFromFork: true, author: "alice")
        #expect(decide(fork, workspaceBranch: "alice-fix/12-x") == .archiveNow)
        #expect(decide(pullRequest("fix/12-x", isFromFork: false, author: "alice"), workspaceBranch: "alice-fix/12-x") == .forget)
        #expect(decide(pullRequest("fix/12-x", isFromFork: true), workspaceBranch: "alice-fix/12-x") == .forget)
    }

    @Test("a fork's head that only ends another workspace's branch does not archive it")
    func keepsAWorkspaceWhoseBranchOnlyEndsInAForkHead() {
        let fork = pullRequest("login", isFromFork: true, author: "alice")
        #expect(decide(fork, workspaceBranch: "perf-login") == .forget)
    }

    @Test("a pull request or a workspace with no branch named is not archived")
    func keepsWhatNamesNoBranch() {
        #expect(decide(pullRequest(""), workspaceBranch: "feat/337-archive-on-merge") == .forget)
        #expect(decide(pullRequest("feat/337-archive-on-merge"), workspaceBranch: " ") == .forget)
        #expect(decide(pullRequest("", isFromFork: true, author: "alice"), workspaceBranch: "alice-") == .forget)
    }

    @Test("a wait whose workspace moved to another branch is dropped rather than archived")
    func dropsAWaitWhenTheBranchMoves() {
        let id = WorkspaceID("valencia")
        var waits = MergeArchiveWaits()
        waits.record(.waitForCommand, for: id, pullRequest: 11, ownBranch: "feat/337-archive-on-merge")

        let moved = waits.settle(
            id, isAgentMidTurn: false, isCommandRunning: false, wasStopped: false, ownBranch: "feat/338-next"
        )

        #expect(moved == .dropMoved)
        #expect(waits.ids.isEmpty)
    }

    @Test("a wait whose workspace is still on the merged branch archives")
    func archivesAWaitOnTheSameBranch() {
        let id = WorkspaceID("valencia")
        var waits = MergeArchiveWaits()
        waits.record(.archiveAfterTurn, for: id, pullRequest: 11, ownBranch: "feat/337-archive-on-merge")

        let settled = waits.settle(
            id, isAgentMidTurn: false, isCommandRunning: false, wasStopped: false,
            ownBranch: "feat/337-archive-on-merge"
        )

        #expect(settled == .archive(pullRequest: 11))
        #expect(waits.ownBranches.isEmpty)
    }
}
