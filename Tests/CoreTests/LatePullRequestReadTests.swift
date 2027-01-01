import Foundation
import Testing
@testable import Core

@Suite("A pull request read that ends after its workspace was archived", .tags(.persistence), .scratchDirectory)
struct LatePullRequestReadTests {
    private let merge = WorkspacePullRequestRecord.Merge(number: 1, head: "abc", ownBranch: "fix/1-own")

    private func archive(_ fixture: OpenPullRequestFixture) async throws {
        try await fixture.store.update(workspaceID: fixture.workspace.id) { $0.archive() }
        try await fixture.store.forgetPullRequestRecord(workspaceID: fixture.workspace.id)
    }

    @Test("the list of open pull requests that arrives late leaves no record")
    func listEndsLate() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        _ = await fixture.check([(1, "fix/1-own")])
        #expect(try await fixture.record().own == [1])

        _ = await GitHub.$commandOverride.withValue({ _, _ in
            try await archive(fixture)
            return ShellResult(status: 0, stdout: #"[{"number":1,"headRefName":"fix/1-own"}]"#, stderr: "")
        }) { await OpenPullRequestGate.check(fixture.workspace, store: fixture.store, maxAge: .zero) }

        #expect(try await fixture.store.workspace(id: fixture.workspace.id)?.state == .archived)
        #expect(try await fixture.record().isEmpty)
    }

    @Test("a merge found late starts no archive, and one found between the two steps of an archive neither")
    func mergeFoundLate() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        _ = await fixture.check([(1, "fix/1-own")])
        _ = await fixture.check([])
        #expect(try await fixture.record().settledOwn == 1)

        let found = await SettledPullRequestRead.merge(of: fixture.workspace, store: fixture.store) { number, workspace in
            _ = try? await fixture.store.update(workspaceID: workspace.id) { $0.archive() }
            return PullRequest(
                number: number, title: "", url: "", state: "MERGED", branch: "fix/1-own",
                closedAt: Date(), headCommit: "abc"
            )
        }

        #expect(found == nil)
        #expect(try await fixture.record().settledOwn == 1)
    }

    @Test("a wait asked for once the workspace is archived is not written")
    func waitAskedForLate() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await archive(fixture)
        try await fixture.store.startWaitingToArchive(merge, workspaceID: fixture.workspace.id)
        #expect(try await fixture.record().isEmpty)
    }

    @Test("restoring drops a record left by an earlier version, so the workspace is not archived again")
    func restoreForgetsWhatWasLeft() async throws {
        let repo = try await TempRepo()
        defer { repo.cleanUp() }
        let manager = WorkspaceManager(store: try makeTestStore("late-read-restore"))
        let registered = try await manager.addRepository(at: repo.path)
        let workspace = try await manager.createWorkspace(repo: registered, prompt: "Come back")
        let store = manager.store
        let waiting = WorkspacePullRequestRecord.Merge(number: 1, head: nil, ownBranch: workspace.branch)
        try await store.startWaitingToArchive(waiting, workspaceID: workspace.id)
        let key = "workspace.pullRequests.\(workspace.id.rawValue)"
        let left = try #require(try await store.setting(key))
        try await manager.archive(workspace: workspace, repo: registered, deleteBranch: false)
        try await store.setSetting(key, left)
        #expect(try await store.pullRequestRecord(workspaceID: workspace.id).isWaitingToArchive)

        let restored = try await manager.restore(workspace: workspace, repo: registered).workspace

        let record = try await store.pullRequestRecord(workspaceID: restored.id)
        #expect(record.isEmpty)
        #expect(MergeArchiveSettlement.decide(
            record, workspaceBranch: restored.branch, isEnabled: true, pullRequests: .clear, isBusy: false
        ) == .notWaiting)

        try await store.startWaitingToArchive(waiting, workspaceID: restored.id)
        #expect(try await store.pullRequestRecord(workspaceID: restored.id).isWaitingToArchive)
    }

    @Test("a folder cut again keeps what is known of an active workspace, and drops it for an archived one", arguments: [
        true, false,
    ])
    func recreatedFolder(isActive: Bool) async throws {
        let repo = try await TempRepo()
        defer { repo.cleanUp() }
        let manager = WorkspaceManager(store: try makeTestStore("late-read-recreate"))
        let registered = try await manager.addRepository(at: repo.path)
        let workspace = try await manager.createWorkspace(repo: registered, prompt: "Cut again")
        let store = manager.store
        try await store.updatePullRequestRecord(workspaceID: workspace.id) {
            $0.adopt([OpenPullRequest(number: 2, branch: "fix/2-side")], ownBranch: workspace.branch)
        }
        try await store.recordPullRequestSeenOpen(1, workspaceID: workspace.id)
        if !isActive { try await store.update(workspaceID: workspace.id) { $0.archive() } }
        try FileManager.default.removeItem(atPath: workspace.path)

        try await manager.recreateWorktree(workspace: workspace, repo: registered)

        #expect(try await store.pullRequestRecord(workspaceID: workspace.id).open == (isActive ? [2] : []))
        #expect(try await store.takePullRequestSeenOpen(1, workspaceID: workspace.id) == isActive)
    }
}
