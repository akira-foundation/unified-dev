import Foundation
import Testing
@testable import Core

@Suite("What Archive anyway means")
struct ArchiveDecisionGateTests {
    private func request(checking: Bool, agentMidTurn: Bool = false) -> ArchiveRequest {
        let workspace = Workspace(
            repoID: RepoID.new(), name: "Lighthouse", branch: "lighthouse",
            path: "/tmp/Lighthouse", baseBranch: "main"
        )
        let hazards = ArchiveHazards(isAgentMidTurn: agentMidTurn)
        return checking
            ? ArchiveRequest.checking(workspace: workspace, hazards: hazards)
            : ArchiveRequest(workspace: workspace, report: WorkspaceSafetyReport(), hazards: hazards)
    }

    private let risky = WorkspaceSafetyReport(hasUncommittedChanges: true)

    @Test("pressed while checking, the archive happens with no second question")
    func anywayDoesNotAskAgain() {
        let decision = ArchiveDecisionGate.resolve(
            pressedWhileChecking: true, request: request(checking: true),
            report: risky, isAgentMidTurn: false
        )

        #expect(decision == .archive)
    }

    @Test("a commit made after a merged pull request, while the question was open, asks again")
    func aCommitAfterTheMergedPullRequestAsksAgain() {
        let workspace = Workspace(
            repoID: RepoID.new(), name: "Lighthouse", branch: "lighthouse",
            path: "/tmp/Lighthouse", baseBranch: "main"
        )
        let shown = ArchiveRequest(
            workspace: workspace,
            report: WorkspaceSafetyReport(unpushedCommits: 2, commitsAfterPullRequest: 0),
            hazards: ArchiveHazards(isPullRequestMerged: true, isDeletingBranch: true)
        )
        let fresh = WorkspaceSafetyReport(unpushedCommits: 3, commitsAfterPullRequest: 1)

        let decision = ArchiveDecisionGate.resolve(
            pressedWhileChecking: false, request: shown, report: fresh, isAgentMidTurn: false
        )

        guard case .ask(let again) = decision else {
            Issue.record("a commit after the merged pull request did not ask again")
            return
        }
        #expect(again.losses == ["1 commit that exists on no other branch, tag or remote"])
    }

    @Test("pressed after the report, a report that puts more at risk asks again, as it does today")
    func afterTheReportItStillAsks() {
        let decision = ArchiveDecisionGate.resolve(
            pressedWhileChecking: false, request: request(checking: false),
            report: risky, isAgentMidTurn: false
        )

        guard case .ask(let again) = decision else {
            Issue.record("a riskier report did not ask again")
            return
        }
        #expect(again.isDestructive)
        #expect(!again.isChecking)
    }

    @Test(
        "an agent that started a turn while the popover was up is refused, checking or not",
        arguments: [true, false]
    )
    func anAgentMidTurnIsAlwaysRefused(whileChecking: Bool) {
        let decision = ArchiveDecisionGate.resolve(
            pressedWhileChecking: whileChecking, request: request(checking: whileChecking),
            report: WorkspaceSafetyReport(), isAgentMidTurn: true
        )

        guard case .refuse(let sentence) = decision else {
            Issue.record("an agent mid turn was not refused")
            return
        }
        #expect(sentence.contains("turn"))
    }

    @Test("a check that failed outright still archives when the press was anyway")
    func anywaySurvivesAFailedCheck() {
        let decision = ArchiveDecisionGate.resolve(
            pressedWhileChecking: true, request: request(checking: true),
            report: nil, isAgentMidTurn: false
        )

        #expect(decision == .archive)
    }

    @Test("a check that failed without an anyway asks, and says it could not check")
    func aFailedCheckAsks() {
        let decision = ArchiveDecisionGate.resolve(
            pressedWhileChecking: false, request: request(checking: false),
            report: nil, isAgentMidTurn: false
        )

        guard case .ask(let again) = decision else {
            Issue.record("a failed check did not ask")
            return
        }
        #expect(again.message.contains(ArchiveRequest.uncheckedOnConfirming))
    }

    @Test("a report with nothing new in it archives, anyway or not", arguments: [true, false])
    func aQuietReportArchives(whileChecking: Bool) {
        let decision = ArchiveDecisionGate.resolve(
            pressedWhileChecking: whileChecking, request: request(checking: whileChecking),
            report: WorkspaceSafetyReport(), isAgentMidTurn: false
        )

        #expect(decision == .archive)
    }

    @Test("the archive runs against the report that arrived, not the empty one the question carried")
    func theRealReportIsWhatArchives() {
        let checking = request(checking: true)

        #expect(checking.reportForArchiving(fresh: risky) == risky)
        #expect(checking.reportForArchiving(fresh: nil) == nil)
    }

    @Test("a question that already carried a report keeps it, and a failed check carries none")
    func afinishedQuestionKeepsItsOwnReport() {
        let finished = ArchiveRequest(
            workspace: request(checking: false).workspace, report: risky
        )
        let failed = ArchiveRequest(
            workspace: request(checking: false).workspace,
            report: WorkspaceSafetyReport(),
            problem: ArchiveRequest.uncheckedOnConfirming
        )

        #expect(finished.reportForArchiving(fresh: WorkspaceSafetyReport()) == risky)
        #expect(failed.reportForArchiving(fresh: risky) == nil)
    }

    @Test("a confirmed question accepts the losses it showed, not those that arrived while it was open")
    func theShownLossesAreWhatWasAccepted() {
        let shown = WorkspaceSafetyReport(untrackedFiles: ["shown.txt"])
        let fresh = WorkspaceSafetyReport(untrackedFiles: ["moved.txt"])
        let workspace = request(checking: false).workspace
        let finished = ArchiveRequest(workspace: workspace, report: shown)
        let failed = ArchiveRequest(
            workspace: workspace, report: shown, problem: ArchiveRequest.uncheckedOnConfirming
        )

        #expect(finished.lossesShown(fresh: fresh) == shown)
        #expect(finished.lossesShown(fresh: nil) == shown)
        #expect(failed.lossesShown(fresh: fresh) == shown)
        #expect(failed.lossesShown(fresh: nil) == nil)
        #expect(request(checking: true).lossesShown(fresh: fresh) == fresh)
        #expect(request(checking: true).lossesShown(fresh: nil) == nil)
    }

    @Test("as many commits as were shown, but not the same ones, ask again")
    func swappedCommitsAskAgain() {
        var shown = WorkspaceSafetyReport(unpushedCommits: 1)
        shown.unpushedSHAs = ["first"]
        var fresh = WorkspaceSafetyReport(unpushedCommits: 1)
        fresh.unpushedSHAs = ["second"]
        let shownRequest = ArchiveRequest(
            workspace: request(checking: false).workspace, report: shown,
            hazards: ArchiveHazards(isDeletingBranch: true)
        )

        let changed = ArchiveDecisionGate.resolve(
            pressedWhileChecking: false, request: shownRequest, report: fresh, isAgentMidTurn: false
        )
        let unchanged = ArchiveDecisionGate.resolve(
            pressedWhileChecking: false, request: shownRequest, report: shown, isAgentMidTurn: false
        )

        guard case .ask(let again) = changed else {
            Issue.record("a commit that was never shown did not ask again")
            return
        }
        #expect(again.report == fresh)
        #expect(unchanged == .archive)
    }

    @Test("asking again after the archive script remembers that it ran")
    func askingAgainRemembersTheScript() {
        var shown = WorkspaceSafetyReport(untrackedFiles: ["left.txt"])
        shown.archiveScriptHasRun = true
        let afterTheScript = ArchiveRequest(workspace: request(checking: false).workspace, report: shown)

        let again = afterTheScript.reconfirmation(
            isAgentMidTurn: false, report: WorkspaceSafetyReport(untrackedFiles: ["left.txt", "new.txt"])
        )

        #expect(again?.report.archiveScriptHasRun == true)
    }

    @Test("an agent already named as a loss when the question was asked is not asked about twice")
    func anAgentAlreadyNamedIsNotRefusedAgain() {
        let decision = ArchiveDecisionGate.resolve(
            pressedWhileChecking: false, request: request(checking: false, agentMidTurn: true),
            report: WorkspaceSafetyReport(), isAgentMidTurn: true
        )

        #expect(decision == .archive)
    }
}
