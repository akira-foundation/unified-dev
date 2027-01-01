import Testing
import Foundation
@testable import Core

@Suite("An archive asked for while pull requests may be open", .tags(.persistence), .scratchDirectory)
struct OpenPullRequestGateTests {
    private func pullRequest(_ number: Int, _ state: String, branch: String) -> PullRequest {
        PullRequest(
            number: number, title: "", url: "", state: state, branch: branch,
            closedAt: state == "OPEN" ? nil : Date(), headCommit: "abc"
        )
    }

    private func settle(
        _ fixture: OpenPullRequestFixture, _ standing: OpenPullRequestStanding, isEnabled: Bool = true, isBusy: Bool = false,
        branch: String = "fix/1-own"
    ) async throws -> MergeArchiveSettlement {
        MergeArchiveSettlement.decide(
            try await fixture.record(), workspaceBranch: branch, isEnabled: isEnabled,
            pullRequests: standing, isBusy: isBusy
        )
    }

    @Test("one open pull request blocks the archive, and settling it clears it")
    func onePullRequest() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        #expect(await fixture.check([(1, "fix/1-own")]) == .open([1]))
        #expect(await fixture.check([]) == .clear)
    }

    @Test("every branch worked on counts, and visits, the base and other people's do not")
    func onlyItsOwn() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await fixture.commit(on: "fix/2-side")
        let theirs = try await Shell.check(
            "git", ["commit-tree", "main^{tree}", "-p", "main", "-m", "theirs"], cwd: fixture.repo.path
        ).stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        try await fixture.git(["branch", "feat/theirs", theirs])
        try await fixture.git(["checkout", "-q", "feat/theirs"])
        try await fixture.git(["checkout", "-q", "fix/2-side"])
        #expect(await fixture.check([
            (1, "fix/1-own"), (2, "fix/2-side"), (3, "feat/theirs"), (4, "feat/elsewhere"), (5, "main"),
        ]) == .open([1, 2]))
    }

    @Test("a branch deleted here after it was pushed still counts")
    func deletedBranch() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await fixture.commit(on: "fix/2-side")
        try await fixture.git(["checkout", "-q", "fix/1-own"])
        try await fixture.git(["branch", "-D", "fix/2-side"])
        #expect(await fixture.check([(2, "fix/2-side")]) == .open([2]))
    }

    @Test("merging one of several keeps the workspace until the last is merged or closed")
    func lastOneArchives() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await fixture.commit(on: "fix/2-side")
        #expect(await fixture.check([(1, "fix/1-own"), (2, "fix/2-side")]) == .open([1, 2]))

        let merge = WorkspacePullRequestRecord.Merge(number: 1, head: "abc", ownBranch: "fix/1-own")
        try await fixture.store.startWaitingToArchive(merge, workspaceID: fixture.workspace.id)
        let left = await fixture.check([(1, "fix/1-own"), (2, "fix/2-side")])
        #expect(left == .open([2]))
        #expect(try await settle(fixture, left) == .keepWaiting)

        let done = await fixture.check([])
        #expect(try await settle(fixture, done) == .archive(merge))
        #expect(try await settle(fixture, done, isBusy: true) == .keepWaiting)
        #expect(try await settle(fixture, done, isEnabled: false) == .stopWaiting)
        #expect(try await settle(fixture, done, branch: "fix/3-next") == .stopWaiting)
    }

    @Test("giving up the wait is written down, and keeps what is still open")
    func stopsWaiting() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await fixture.commit(on: "fix/2-side")
        _ = await fixture.check([(1, "fix/1-own"), (2, "fix/2-side")])
        let merge = WorkspacePullRequestRecord.Merge(number: 1, head: "abc", ownBranch: "fix/1-own")
        try await fixture.store.startWaitingToArchive(merge, workspaceID: fixture.workspace.id)
        try await fixture.store.updatePullRequestRecord(workspaceID: fixture.workspace.id) {
            $0.adopt([OpenPullRequest(number: 2, branch: "fix/1-own")], ownBranch: "fix/1-own")
        }
        #expect(try await fixture.record().own == [2])

        try await fixture.store.stopWaitingToArchive(workspaceID: fixture.workspace.id)
        let record = try await fixture.record()
        #expect(!record.isWaitingToArchive)
        #expect(record.own.isEmpty)
        #expect(record.open == [2])
        #expect(try await settle(fixture, .clear) == .notWaiting)
    }

    @Test("a single merged pull request archives at once, as it always has")
    func singleArchives() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        #expect(try await settle(fixture, .clear) == .notWaiting)
        let merge = WorkspacePullRequestRecord.Merge(number: 1, head: nil, ownBranch: "fix/1-own")
        try await fixture.store.startWaitingToArchive(merge, workspaceID: fixture.workspace.id)
        #expect(try await settle(fixture, await fixture.check([])) == .archive(merge))
    }

    @Test("the merge of the workspace's own pull request is found while another branch is checked out")
    func ownMergeIsFound() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await fixture.commit(on: "fix/2-side")
        _ = await fixture.check([(1, "fix/1-own"), (2, "fix/2-side")])
        _ = await fixture.check([(2, "fix/2-side")])
        let merged = pullRequest(1, "MERGED", branch: "fix/1-own")
        let found = await SettledPullRequestRead.merge(of: fixture.workspace, store: fixture.store) { number, _ in
            number == 1 ? merged : nil
        }
        #expect(found == WorkspacePullRequestRecord.Merge(number: 1, head: "abc", ownBranch: "fix/1-own"))
        let again = await SettledPullRequestRead.merge(of: fixture.workspace, store: fixture.store) { _, _ in
            Issue.record("a settled pull request was read twice")
            return merged
        }
        #expect(again == nil)
    }

    @Test("an own pull request closed without merging does not archive, and one still open is asked about again")
    func ownClosedOrOpen() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        _ = await fixture.check([(1, "fix/1-own")])
        _ = await fixture.check([])
        for state in ["OPEN", "CLOSED"] {
            let read = pullRequest(1, state, branch: "fix/1-own")
            let found = await SettledPullRequestRead.merge(of: fixture.workspace, store: fixture.store) { _, _ in read }
            #expect(found == nil)
            #expect(try await fixture.record().settledOwn == (state == "OPEN" ? 1 : nil))
        }
    }

    @Test("of two pull requests on the workspace's own branch, the merged one is found either way round")
    func twoOnOwnBranch() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        _ = await fixture.check([(2, "fix/1-own"), (1, "fix/1-own")])
        _ = await fixture.check([(2, "fix/1-own")])
        let closed = pullRequest(1, "CLOSED", branch: "fix/1-own")
        let first = await SettledPullRequestRead.merge(of: fixture.workspace, store: fixture.store) { _, _ in closed }
        #expect(first == nil)
        _ = await fixture.check([])
        let merged = pullRequest(2, "MERGED", branch: "fix/1-own")
        let second = await SettledPullRequestRead.merge(of: fixture.workspace, store: fixture.store) { number, _ in
            number == 2 ? merged : nil
        }
        #expect(second?.number == 2)
    }

    @Test("a wait with nothing left open is told apart from one that still has something open")
    func nothingLeftOpen() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        #expect(try await !fixture.record().hasNothingLeftOpen)
        _ = await fixture.check([(1, "fix/1-own"), (3, "fix/1-own")])
        let merge = WorkspacePullRequestRecord.Merge(number: 1, head: nil, ownBranch: "fix/1-own")
        try await fixture.store.startWaitingToArchive(merge, workspaceID: fixture.workspace.id)
        #expect(try await !fixture.record().hasNothingLeftOpen)
        _ = await fixture.check([])
        #expect(try await fixture.record().hasNothingLeftOpen)
    }

    @Test("a pull request already known stays counted once the reflog no longer shows the work")
    func knownStaysKnown() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await fixture.commit(on: "fix/2-side")
        #expect(await fixture.check([(2, "fix/2-side")]) == .open([2]))
        try await fixture.git(["reflog", "expire", "--expire=now", "--all"])
        #expect(await fixture.check([(2, "fix/2-side"), (3, "feat/theirs")]) == .open([2]))
    }

    @Test("an agent's archive is refused with the numbers, before anything is booked")
    func bridge() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        let tool = WorkspaceArchiveTool { _ in
            Issue.record("an archive with a pull request open reached the lifecycle")
            return .archived
        }
        let request = MCPRequest(
            id: .integer(1), method: "workspace_archive",
            params: .object(["id": .string(fixture.workspace.id.rawValue)])
        )
        let result = await fixture.answering([(1, "fix/1-own")]) {
            await tool.call(request, as: .owner, store: fixture.store)
        }
        #expect(result.isError)
        #expect(result.text.contains("#1 is still open"))
    }

    @Test("an agent's archive is refused when nobody could be asked")
    func bridgeOffline() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        let tool = WorkspaceArchiveTool { _ in
            Issue.record("an unchecked archive reached the lifecycle")
            return .archived
        }
        let request = MCPRequest(
            id: .integer(1), method: "workspace_archive",
            params: .object(["id": .string(fixture.workspace.id.rawValue)])
        )
        let offline = await fixture.offline { await tool.call(request, as: .owner, store: fixture.store) }
        #expect(offline.isError)
        #expect(offline.text.contains(OpenPullRequestStanding.uncheckedSentence))
    }

    @Test("a record with nothing in it leaves no row behind")
    func recordIsForgotten() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        _ = await fixture.check([(1, "fix/1-own")])
        #expect(try await fixture.record().open == [1])
        try await fixture.store.forgetPullRequestRecord(workspaceID: fixture.workspace.id)
        #expect(try await fixture.record().isEmpty)
    }
}
