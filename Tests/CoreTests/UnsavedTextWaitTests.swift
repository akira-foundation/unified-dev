import Foundation
import Testing
@testable import Core

@Suite("What an archive nobody confirms does about text that is not saved", .tags(.persistence), .scratchDirectory)
struct UnsavedTextWaitTests {
    private let merge = WorkspacePullRequestRecord.Merge(number: 7, head: "abc", ownBranch: "fix/7-own")
    private let files = ["Sources/App.swift"]

    private func settle(
        waiting: Bool = true, branch: String = "fix/7-own", isEnabled: Bool = true,
        pullRequests: OpenPullRequestStanding = .clear, isBusy: Bool = false, unsavedFiles: [String]
    ) -> MergeArchiveSettlement {
        var record = WorkspacePullRequestRecord()
        if waiting { record.startWaiting(for: merge) }
        return .decide(
            record, workspaceBranch: branch, isEnabled: isEnabled, pullRequests: pullRequests,
            isBusy: isBusy, unsavedFiles: unsavedFiles
        )
    }

    @Test("a merged workspace waits for the text, and goes once it is saved or discarded")
    func waits() {
        #expect(settle(unsavedFiles: files) == .waitForUnsavedText(files))
        #expect(settle(unsavedFiles: []) == .archive(merge))
    }

    @Test("text that is not saved starts no wait and keeps none that is over")
    func startsNothing() {
        #expect(settle(waiting: false, unsavedFiles: files) == .notWaiting)
        #expect(settle(isEnabled: false, unsavedFiles: files) == .stopWaiting)
        #expect(settle(branch: "fix/8-next", unsavedFiles: files) == .stopWaiting)
    }

    @Test("an open pull request or work still running is what holds it first")
    func otherReasonsFirst() {
        #expect(settle(pullRequests: .open([8]), unsavedFiles: files) == .keepWaiting)
        #expect(settle(isBusy: true, unsavedFiles: files) == .keepWaiting)
    }

    @Test("the reason is said once for each time the text is there, not on every poll")
    func saidOnce() {
        let id = WorkspaceID.new()
        var waits = MergeArchiveWaits()
        let first = waits.announceUnsavedText(in: id)
        waits.noteUnsavedText(files, in: id)
        let second = waits.announceUnsavedText(in: id)
        let elsewhere = waits.announceUnsavedText(in: .new())
        waits.noteUnsavedText([], in: id)
        let afterSaving = waits.announceUnsavedText(in: id)
        waits.forget(id)
        let afterForgetting = waits.announceUnsavedText(in: id)
        #expect(first && elsewhere && afterSaving && afterForgetting)
        #expect(!second)
    }

    @Test("a refusal over the text keeps the wait, unless an archive script would run again")
    func refusedOverTheText() {
        func retries(_ files: [String], script: Bool) -> Bool {
            MergeArchiveSettlement.isWorthRetrying(
                "text", openPullRequests: [], unsavedFiles: files, hasArchiveScript: script
            )
        }
        #expect(retries(files, script: false))
        #expect(!retries(files, script: true))
        #expect(!retries([], script: false))
    }

    @Test("a file name with a line break in it stays on one line")
    func lineBreakInName() {
        #expect(UnsavedText.refusal(["a\nb.swift"])?.contains("1 file: a b.swift.") == true)
    }

    @Test("the notice names the workspace, the files and what ends the wait")
    func notice() {
        let notice = UnsavedText.noticeAfterMerging("Harbour", files: ["a.swift", "b.swift"])
        #expect(notice.contains("Harbour merged and stays in the sidebar"))
        #expect(notice.contains("2 files: a.swift, b.swift"))
        #expect(notice.contains("saved or discarded"))
        #expect(notice.contains("by hand"))
    }

    @Test("an agent's archive is refused with the file, before anything is booked", arguments: [true, false])
    func agentIsRefused(asOwner: Bool) async throws {
        let store = try makeTestStore("unsaved-text-tool")
        let repo = try await store.upsert(Repo(name: "app", path: TestScratch.unique("repo")))
        let workspace = try await store.upsert(Workspace(
            repoID: repo.id, name: "Harbour", branch: "fix/7-own", path: TestScratch.unique("worktree"),
            baseBranch: "main"
        ))
        let session = try await store.upsert(Session(workspaceID: workspace.id))
        let path = workspace.path
        let tool = WorkspaceArchiveTool(unsavedText: { $0 == path ? ["Sources/App.swift"] : [] }) { _ in
            Issue.record("an archive over text that is not saved reached the lifecycle")
            return .archived
        }
        let request = MCPRequest(
            id: .integer(1), method: "workspace_archive",
            params: .object(asOwner ? ["id": .string(workspace.id.rawValue)] : [:])
        )
        let identity = asOwner
            ? .owner : BridgeIdentity(sessionID: session.id, workspaceID: workspace.id, role: .workspace)
        let result = await tool.call(request, as: identity, store: store)
        #expect(result.isError)
        #expect(result.text.contains("not saved in 1 file: Sources/App.swift"))
    }
}
