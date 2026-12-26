import Testing
import Foundation
@testable import Core

@Suite("What an open pull request means for an archive")
struct OpenPullRequestStandingTests {
    private let answered = OpenPullRequestsRead.open([], ownForks: [])

    @Test("an answer decides on what is open, whatever was seen before")
    func answeredRead() {
        #expect(OpenPullRequestStanding.resolve(answered, open: [], lastSeenOpen: [3]) == .clear)
        #expect(OpenPullRequestStanding.resolve(answered, open: [3], lastSeenOpen: []) == .open([3]))
    }

    @Test("without an answer the last known state decides, and with none it is left unchecked")
    func failedRead() {
        #expect(OpenPullRequestStanding.resolve(.unavailable, open: [], lastSeenOpen: [3]) == .lastSeenOpen([3]))
        #expect(OpenPullRequestStanding.resolve(.unavailable, open: [], lastSeenOpen: []) == .unchecked)
        #expect(OpenPullRequestStanding.resolve(.noService, open: [], lastSeenOpen: [3]) == .lastSeenOpen([3]))
        #expect(OpenPullRequestStanding.resolve(.noService, open: [], lastSeenOpen: []) == .clear)
        #expect(OpenPullRequestStanding.resolve(.noRemote, open: [], lastSeenOpen: [3]) == .clear)
    }

    @Test("the refusal names every pull request")
    func refusal() {
        #expect(OpenPullRequestStanding.open([12]).refusal == "#12 is still open. Merge or close it before archiving.")
        #expect(OpenPullRequestStanding.open([14, 12, 13]).refusal
            == "#12, #13 and #14 are still open. Merge or close them before archiving.")
        #expect(OpenPullRequestStanding.lastSeenOpen([12, 14]).refusal?.hasPrefix("#12 and #14 were open when") == true)
        #expect(OpenPullRequestStanding.clear.refusal == nil)
        #expect(OpenPullRequestStanding.unchecked.refusal == nil)
        #expect(OpenPullRequestStanding.unchecked.unattendedRefusal?.contains("could not check") == true)
        #expect(OpenPullRequestStanding.clear.unattendedRefusal == nil)
    }

    @Test("the notice after a merge says what is left and why the workspace stays")
    func notice() {
        #expect(OpenPullRequestStanding.open([12, 14]).noticeAfterMerging("valencia") == """
            valencia merged and stays in the sidebar. #12 and #14 are still open. \
            It will be archived once they are merged or closed.
            """)
        #expect(OpenPullRequestStanding.unchecked.noticeAfterMerging("valencia")?.contains("could not check") == true)
        #expect(OpenPullRequestStanding.clear.noticeAfterMerging("valencia") == nil)
    }

    @Test("only a check that could not be made, or a pull request still open, keeps the wait")
    func worthRetrying() {
        func retries(_ reason: String?, _ open: [Int] = []) -> Bool {
            MergeArchiveSettlement.isWorthRetrying(reason ?? "", openPullRequests: open)
        }
        #expect(retries(MergeArchiveInFlight.unreadable))
        #expect(retries(OpenPullRequestStanding.unchecked.unattendedRefusal))
        #expect(retries(OpenPullRequestStanding.open([3]).refusal, [3]))
        #expect(retries(OpenPullRequestStanding.lastSeenOpen([3]).refusal, [3]))
        #expect(!retries(MergeArchiveInFlight.tooManyBranches, [3]))
        #expect(!retries("fix/a has 1 commit that is not pushed."))
        #expect(!retries(""))
    }

    @Test("the row is marked for what its own pull request does not already show")
    func mark() {
        let current = PullRequest(number: 12, title: "", url: "", state: "OPEN", branch: "a", closedAt: nil)
        #expect(OpenPullRequestMark(open: [], isWaitingToArchive: true, current: nil) == nil)
        #expect(OpenPullRequestMark(open: [12], isWaitingToArchive: false, current: current) == nil)
        #expect(OpenPullRequestMark(open: [12], isWaitingToArchive: true, current: current)?.count == "1")
        #expect(OpenPullRequestMark(open: [12, 14], isWaitingToArchive: false, current: current)?.count == "2")
        #expect(OpenPullRequestMark(open: [14], isWaitingToArchive: true, current: nil)?.help
            == "#14 is still open. This workspace will be archived once it is merged or closed.")
    }

    @Test("a merged pull request offers a blocked archive while another is open")
    func mergedStanding() {
        let merged = PullRequest(number: 11, title: "One", url: "", state: "MERGED", branch: "a", closedAt: Date())
        let blocked = PullRequestStanding.of(
            branch: "a", baseBranch: "main", pullRequest: merged, openPullRequests: [12, 14]
        )
        #expect(blocked.button?.isBlocked == true)
        #expect(blocked.secondary == "Merged, #12 and #14 are still open")
        #expect(blocked.button?.sentence == OpenPullRequestStanding.open([12, 14]).refusal)
        let free = PullRequestStanding.of(branch: "a", baseBranch: "main", pullRequest: merged, openPullRequests: [11])
        #expect(free.button?.isBlocked == false)
        #expect(free.secondary == "Merged into main")
    }
}

@Suite("Archiving by hand against an open pull request")
struct ArchiveOpenPullRequestTests {
    private let workspace = Workspace(
        repoID: RepoID("r"), name: "valencia", branch: "fix/a", path: "/tmp/valencia", baseBranch: "main"
    )

    private func decide(
        _ standing: OpenPullRequestStanding, hazards: ArchiveHazards = ArchiveHazards(), isChecking: Bool = false,
        report: WorkspaceSafetyReport? = WorkspaceSafetyReport()
    ) -> ArchiveDecisionGate.Decision {
        ArchiveDecisionGate.resolve(
            pressedWhileChecking: isChecking,
            request: ArchiveRequest(
                workspace: workspace, report: WorkspaceSafetyReport(), hazards: hazards, isChecking: isChecking
            ),
            report: report, isAgentMidTurn: false, pullRequests: standing
        )
    }

    @Test("a confirmation is refused once a pull request is open, pressed early or not", arguments: [true, false])
    func confirmationIsRefused(isChecking: Bool) {
        #expect(decide(.open([12]), isChecking: isChecking)
            == .refuse("#12 is still open. Merge or close it before archiving."))
        #expect(decide(.clear, isChecking: isChecking) == .archive)
    }

    @Test("a confirmation that never said the check failed is asked again, and once said it archives")
    func uncheckedAsksOnce() throws {
        guard case .ask(let again) = decide(.unchecked, isChecking: true) else {
            Issue.record("an unchecked archive went ahead without saying so")
            return
        }
        #expect(!again.isChecking)
        #expect(again.message.contains(OpenPullRequestStanding.uncheckedSentence))
        #expect(decide(.unchecked, hazards: again.hazards) == .archive)
    }

    @Test("a safe workspace that could not be checked asks first, and refuses with nobody there")
    func uncheckedSequence() {
        let hazards = ArchiveHazards(arePullRequestsUnchecked: true)
        let asked = ArchiveSequence.afterChecking(
            .checked(WorkspaceSafetyReport()), workspace: workspace, deleteBranch: nil, hazards: hazards,
            alwaysConfirm: false, allowsConfirmation: true
        )
        #expect(asked.updates.first?.request?.message.contains(OpenPullRequestStanding.uncheckedSentence) == true)
        #expect(asked.updates.first?.request?.severity == .worthMentioning)
        let unattended = ArchiveSequence.afterChecking(
            .checked(WorkspaceSafetyReport()), workspace: workspace, deleteBranch: nil, hazards: hazards,
            alwaysConfirm: false, allowsConfirmation: false
        )
        #expect(unattended.updates.isEmpty)
        #expect(unattended.refusal?.contains(OpenPullRequestStanding.uncheckedSentence) == true)
    }

    @Test("a refusal takes the question off the screen")
    func refusalWithdraws() {
        let step = ArchiveSequence.refusing(workspace, because: "no", allowsConfirmation: true)
        #expect(step == ArchiveStep(updates: [.withdraw(workspace.id)], refusal: "no"))
        #expect(ArchiveSequence.refusing(workspace, because: "no", allowsConfirmation: false).updates.isEmpty)
    }
}
