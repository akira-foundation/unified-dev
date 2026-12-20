import Testing
import Foundation
@testable import Core

@Suite("Recreating the folder of a live workspace", .tags(.git, .destructive), .scratchDirectory, .serialized)
struct WorktreeRecreateTests {
    private func makeWorkspace() async throws -> (repo: TempRepo, registered: Repo, manager: WorkspaceManager, workspace: Workspace) {
        let repo = try await TempRepo()
        let manager = WorkspaceManager(store: try makeTestStore("recreate"))
        let registered = try await manager.addRepository(at: repo.path)
        let workspace = try await manager.createWorkspace(repo: registered, prompt: "Orchestrate the project")
        return (repo, registered, manager, workspace)
    }

    private func commit(in worktree: String, message: String) async throws {
        try await Shell.check("git", ["add", "-A"], cwd: worktree)
        try await Shell.check("git", [
            "-c", "user.email=test@unifieddev.local", "-c", "user.name=Unified Dev Test",
            "-c", "commit.gpgsign=false", "commit", "-q", "-m", message,
        ], cwd: worktree)
    }

    @Test("a folder deleted by hand comes back at the same path on the branch it had, with its commits")
    func branchStillThere() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }

        try TempRepo(existing: workspace.path).write("plan.md", "committed\n")
        try await commit(in: workspace.path, message: "plan")
        let sha = try await Git.headSHA(of: workspace.path)
        try FileManager.default.removeItem(atPath: workspace.path)

        let outcome = try await manager.recreateWorktree(workspace: workspace, repo: registered)

        #expect(outcome.source == .localBranch)
        #expect(outcome.workspace.path == workspace.path)
        #expect(try await Git.currentBranch(of: workspace.path) == workspace.branch)
        #expect(try await Git.headSHA(of: workspace.path) == sha)
    }

    @Test("a folder and branch both deleted come back as a new branch of the same name cut from the base")
    func branchGoneToo() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }

        let baseSHA = try await Git.headSHA(of: repo.path)
        try FileManager.default.removeItem(atPath: workspace.path)
        try await Shell.check("git", ["worktree", "prune"], cwd: repo.path)
        try await Shell.check("git", ["branch", "-D", workspace.branch], cwd: repo.path)
        #expect(await manager.restoreSource(workspace: workspace, repo: registered) == .gone)

        let outcome = try await manager.recreateWorktree(workspace: workspace, repo: registered)

        #expect(outcome.source == .baseBranch)
        #expect(outcome.workspace.path == workspace.path)
        #expect(outcome.workspace.state == .active)
        #expect(try await Git.currentBranch(of: workspace.path) == workspace.branch)
        #expect(try await Git.headSHA(of: workspace.path) == baseSHA)
    }

    @Test("a branch deleted here but still on the remote comes back from the remote, with its commits")
    func branchOnlyOnTheRemote() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        let remote = TestScratch.unique("unifieddev-remote") + ".git"
        try await Shell.check("git", ["init", "-q", "--bare", remote])
        try await Shell.check("git", ["remote", "add", "origin", remote], cwd: repo.path)

        try TempRepo(existing: workspace.path).write("plan.md", "pushed\n")
        try await commit(in: workspace.path, message: "plan")
        let sha = try await Git.headSHA(of: workspace.path)
        try await Shell.check("git", ["push", "-q", "-u", "origin", workspace.branch], cwd: workspace.path)
        try FileManager.default.removeItem(atPath: workspace.path)
        try await Shell.check("git", ["worktree", "prune"], cwd: repo.path)
        try await Shell.check("git", ["branch", "-D", workspace.branch], cwd: repo.path)

        let outcome = try await manager.recreateWorktree(workspace: workspace, repo: registered)

        #expect(outcome.source == .remoteBranch(ref: "refs/remotes/origin/\(workspace.branch)"))
        #expect(outcome.workspace.path == workspace.path)
        #expect(try await Git.headSHA(of: workspace.path) == sha)
    }

    @Test("a branch gone everywhere is cut from the remote's base, not from a stale local copy of it")
    func branchGoneCutsFromTheRemoteBase() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        let remote = TestScratch.unique("unifieddev-remote") + ".git"
        try await Shell.check("git", ["init", "-q", "--bare", remote])
        try await Shell.check("git", ["remote", "add", "origin", remote], cwd: repo.path)

        let stale = try await Git.headSHA(of: repo.path)
        try repo.write("tide.md", "ahead\n")
        try await commit(in: repo.path, message: "tide")
        let ahead = try await Git.headSHA(of: repo.path)
        try await Shell.check("git", ["push", "-q", "origin", "HEAD:refs/heads/\(workspace.baseBranch)"], cwd: repo.path)
        try await Shell.check("git", ["reset", "-q", "--hard", stale], cwd: repo.path)

        try FileManager.default.removeItem(atPath: workspace.path)
        try await Shell.check("git", ["worktree", "prune"], cwd: repo.path)
        try await Shell.check("git", ["branch", "-D", workspace.branch], cwd: repo.path)

        let outcome = try await manager.recreateWorktree(workspace: workspace, repo: registered)

        #expect(outcome.source == .baseBranch)
        #expect(try await Git.headSHA(of: workspace.path) == ahead)
        #expect(ahead != stale)
    }

    private func dropBranchAndFolder(of workspace: Workspace, in repo: TempRepo) async throws {
        try FileManager.default.removeItem(atPath: workspace.path)
        try await Shell.check("git", ["worktree", "prune"], cwd: repo.path)
        try await Shell.check("git", ["branch", "-D", workspace.branch], cwd: repo.path)
    }

    private func addUnreachableOrigin(to repo: TempRepo) async throws {
        let nowhere = TestScratch.unique("unreachable-remote") + ".git"
        try await Shell.check("git", ["remote", "add", "origin", nowhere], cwd: repo.path)
    }

    @Test("a branch gone here, with its remote out of reach and no copy of it, is not cut again from the base")
    func unreachableRemoteRefusesToCutFromTheBase() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await addUnreachableOrigin(to: repo)
        try await dropBranchAndFolder(of: workspace, in: repo)

        #expect(await manager.restoreSource(workspace: workspace, repo: registered) == .unconfirmed(remote: "origin"))
        await #expect(throws: WorkspaceRestoreRefusal.remoteUnreachable(branch: workspace.branch, remote: "origin")) {
            try await manager.recreateWorktree(workspace: workspace, repo: registered)
        }

        #expect(!FileManager.default.fileExists(atPath: workspace.path))
        #expect(!(await Git.branchExists(workspace.branch, in: repo.path)))
    }

    @Test("the refusal names the branch and the remote it could not reach")
    func unreachableRemoteRefusalNamesBoth() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await addUnreachableOrigin(to: repo)
        try await dropBranchAndFolder(of: workspace, in: repo)

        do {
            try await manager.recreateWorktree(workspace: workspace, repo: registered)
            Issue.record("recreating went ahead with the remote out of reach")
        } catch let refusal as WorkspaceRestoreRefusal {
            guard case let .remoteUnreachable(branch, remote) = refusal else {
                Issue.record("refused for another reason: \(refusal)")
                return
            }
            #expect(branch == workspace.branch)
            #expect(remote == "origin")
        }
    }

    @Test("a remote out of reach still lets the folder come back from the copy of the branch already fetched")
    func unreachableRemoteWithATrackingRefUsesIt() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try TempRepo(existing: workspace.path).write("plan.md", "fetched\n")
        try await commit(in: workspace.path, message: "plan")
        let sha = try await Git.headSHA(of: workspace.path)
        try await addUnreachableOrigin(to: repo)
        try await Shell.check(
            "git", ["update-ref", "refs/remotes/origin/\(workspace.branch)", sha], cwd: repo.path
        )
        try await dropBranchAndFolder(of: workspace, in: repo)

        let outcome = try await manager.recreateWorktree(workspace: workspace, repo: registered)

        #expect(outcome.source == .remoteBranch(ref: "refs/remotes/origin/\(workspace.branch)"))
        #expect(try await Git.headSHA(of: workspace.path) == sha)
    }

    @Test("an archived workspace is not restored either while its remote cannot be reached")
    func unreachableRemoteRefusesTheArchivedRestore() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await manager.archive(workspace: workspace, repo: registered, deleteBranch: true)
        try await addUnreachableOrigin(to: repo)

        await #expect(throws: WorkspaceRestoreRefusal.remoteUnreachable(branch: workspace.branch, remote: "origin")) {
            try await manager.restore(workspace: workspace, repo: registered)
        }
        #expect(!(await Git.branchExists(workspace.branch, in: repo.path)))
    }

    @Test("asking a remote for a branch tells present, absent and unreachable apart")
    func remoteBranchPresence() async throws {
        let (repo, _, _, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        let remote = TestScratch.unique("unifieddev-remote") + ".git"
        try await Shell.check("git", ["init", "-q", "--bare", remote])
        try await Shell.check("git", ["remote", "add", "origin", remote], cwd: repo.path)
        try await Shell.check("git", ["push", "-q", "origin", workspace.branch], cwd: repo.path)
        let nowhere = TestScratch.unique("unreachable-remote") + ".git"
        try await Shell.check("git", ["remote", "add", "elsewhere", nowhere], cwd: repo.path)

        #expect(await Git.remoteHasBranch(workspace.branch, remote: "origin", in: repo.path) == true)
        #expect(await Git.remoteHasBranch("never-pushed", remote: "origin", in: repo.path) == false)
        #expect(await Git.remoteHasBranch(workspace.branch, remote: "elsewhere", in: repo.path) == nil)
        #expect(await Git.remoteHasBranch("..bad", remote: "origin", in: repo.path) == false)
        #expect(await Git.remoteHasBranch(workspace.branch, remote: "-bad", in: repo.path) == nil)
    }

    @Test("reading the changes without fetching never reads a remote out of reach as unconfirmed")
    func withoutFetchingTheRemoteIsNotAsked() async throws {
        let (repo, _, _, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await addUnreachableOrigin(to: repo)
        try await dropBranchAndFolder(of: workspace, in: repo)

        let source = await RestoreSource.find(
            branch: workspace.branch, base: workspace.baseBranch, in: repo.path, fetching: false
        )
        #expect(source == .gone)
    }

    @Test("a remote written as a URL with credentials is never named in what the owner is told")
    func credentialsInAPushURLAreNotShown() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await addUnreachableOrigin(to: repo)
        try await Shell.check(
            "git", ["config", "remote.pushdefault", "https://someone@127.0.0.1:9/estuary.git"],
            cwd: repo.path
        )
        try await dropBranchAndFolder(of: workspace, in: repo)

        let source = await manager.restoreSource(workspace: workspace, repo: registered)
        #expect(source == .unconfirmed(remote: "origin"))
        #expect(!source.explanation(branch: workspace.branch).contains("someone"))
    }

    @Test("a remote whose configured name looks like a URL is still asked, and named only as its remote")
    func aURLShapedRemoteNameIsAskedButNotShown() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        let nowhere = TestScratch.unique("unreachable-remote") + ".git"
        try await Shell.check("git", ["remote", "add", "someone@estuary", nowhere], cwd: repo.path)
        try await Shell.check("git", ["config", "remote.pushdefault", "someone@estuary"], cwd: repo.path)
        try await dropBranchAndFolder(of: workspace, in: repo)

        #expect(await manager.restoreSource(workspace: workspace, repo: registered) == .unconfirmed(remote: "its remote"))
    }

    @Test("a reachable remote under a URL-shaped name that lacks the branch lets the folder be cut from the base")
    func aURLShapedRemoteThatLacksTheBranchIsGone() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        let remote = TestScratch.unique("unifieddev-remote") + ".git"
        try await Shell.check("git", ["init", "-q", "--bare", remote])
        try await Shell.check("git", ["remote", "add", "someone@estuary", remote], cwd: repo.path)
        try await Shell.check("git", ["config", "remote.pushdefault", "someone@estuary"], cwd: repo.path)
        try await dropBranchAndFolder(of: workspace, in: repo)

        #expect(await manager.restoreSource(workspace: workspace, repo: registered) == .gone)
    }

    @Test("a fetch that fails while the remote still lists the branch is not cut again from the base")
    func failedFetchWithTheBranchListedIsUnconfirmed() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        let remote = TestScratch.unique("unifieddev-remote") + ".git"
        try await Shell.check("git", ["init", "-q", "--bare", remote])
        try await Shell.check("git", ["remote", "add", "origin", remote], cwd: repo.path)
        try await Shell.check("git", ["push", "-q", "origin", workspace.branch], cwd: repo.path)
        let sha = try await Git.headSHA(of: repo.path)
        try await dropBranchAndFolder(of: workspace, in: repo)
        try await Shell.check("git", ["update-ref", "-d", "refs/remotes/origin/\(workspace.branch)"], cwd: repo.path)
        try await Shell.check(
            "git", ["update-ref", "refs/remotes/origin/\(workspace.branch)/blocks-the-fetch", sha], cwd: repo.path
        )

        #expect(await manager.restoreSource(workspace: workspace, repo: registered) == .unconfirmed(remote: "origin"))
    }

    @Test("a branch with no remote to publish to still asks the project's remote before cutting from the base")
    func noPublishRemoteStillAsksTheProjectRemote() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await addUnreachableOrigin(to: repo)
        try await dropBranchAndFolder(of: workspace, in: repo)
        try await Shell.check("git", ["config", "branch.\(workspace.branch).merge", "refs/pull/7/head"], cwd: repo.path)
        try await Shell.check("git", ["config", "branch.\(workspace.branch).remote", "origin"], cwd: repo.path)

        #expect(await manager.restoreSource(workspace: workspace, repo: registered) == .unconfirmed(remote: "origin"))
    }

    @Test("a push remote that is not a configured remote counts as no remote")
    func anUnconfiguredRemoteCountsAsNone() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await Shell.check("git", ["config", "remote.pushdefault", "upstream"], cwd: repo.path)
        try await dropBranchAndFolder(of: workspace, in: repo)

        #expect(await manager.restoreSource(workspace: workspace, repo: registered) == .gone)
    }

    @Test("a branch pushed only to a second remote is found there, not cut again from the base")
    func branchOnlyOnASecondRemote() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        let origin = TestScratch.unique("unifieddev-origin") + ".git"
        let fork = TestScratch.unique("unifieddev-fork") + ".git"
        try await Shell.check("git", ["init", "-q", "--bare", origin])
        try await Shell.check("git", ["init", "-q", "--bare", fork])
        try await Shell.check("git", ["remote", "add", "origin", origin], cwd: repo.path)
        try await Shell.check("git", ["remote", "add", "fork", fork], cwd: repo.path)
        try await Shell.check("git", ["push", "-q", "fork", workspace.branch], cwd: repo.path)
        try await dropBranchAndFolder(of: workspace, in: repo)
        try await Shell.check("git", ["update-ref", "-d", "refs/remotes/fork/\(workspace.branch)"], cwd: repo.path)

        #expect(
            await manager.restoreSource(workspace: workspace, repo: registered)
                == .remoteBranch(ref: "refs/remotes/fork/\(workspace.branch)")
        )
    }

    private func addBareRemote(_ name: String, to repo: TempRepo) async throws {
        let path = TestScratch.unique("unifieddev-\(name)") + ".git"
        try await Shell.check("git", ["init", "-q", "--bare", path])
        try await Shell.check("git", ["remote", "add", name, path], cwd: repo.path)
    }

    @Test("an origin out of reach is not settled by a second remote that lacks the branch")
    func unansweredOriginBeatsAnAbsentSecondRemote() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await addUnreachableOrigin(to: repo)
        try await addBareRemote("fork", to: repo)
        try await dropBranchAndFolder(of: workspace, in: repo)

        #expect(await manager.restoreSource(workspace: workspace, repo: registered) == .unconfirmed(remote: "origin"))
    }

    @Test("an origin out of reach is not settled by a stale copy on a second remote")
    func unansweredOriginBeatsAStaleSecondCopy() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await addUnreachableOrigin(to: repo)
        try await addBareRemote("fork", to: repo)
        let sha = try await Git.headSHA(of: repo.path)
        try await dropBranchAndFolder(of: workspace, in: repo)
        try await Shell.check("git", ["update-ref", "refs/remotes/fork/\(workspace.branch)", sha], cwd: repo.path)

        #expect(await manager.restoreSource(workspace: workspace, repo: registered) == .unconfirmed(remote: "origin"))
    }

    @Test("an origin out of reach does not stop the folder coming back from a second remote fetched just now")
    func freshSecondRemoteIsUsedDespiteAnUnansweredOrigin() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await addUnreachableOrigin(to: repo)
        try await addBareRemote("fork", to: repo)
        try await Shell.check("git", ["push", "-q", "fork", workspace.branch], cwd: repo.path)
        try await dropBranchAndFolder(of: workspace, in: repo)
        try await Shell.check("git", ["update-ref", "-d", "refs/remotes/fork/\(workspace.branch)"], cwd: repo.path)

        #expect(
            await manager.restoreSource(workspace: workspace, repo: registered)
                == .remoteBranch(ref: "refs/remotes/fork/\(workspace.branch)")
        )
    }

    @Test("when two remotes have the branch, the publish remote's copy is the one used")
    func publishRemoteWinsWhenBothHaveIt() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        try await addBareRemote("origin", to: repo)
        try await addBareRemote("fork", to: repo)
        try await Shell.check("git", ["push", "-q", "origin", workspace.branch], cwd: repo.path)
        try await Shell.check("git", ["push", "-q", "fork", workspace.branch], cwd: repo.path)
        try await dropBranchAndFolder(of: workspace, in: repo)
        try await Shell.check("git", ["config", "remote.pushdefault", "fork"], cwd: repo.path)

        #expect(
            await manager.restoreSource(workspace: workspace, repo: registered)
                == .remoteBranch(ref: "refs/remotes/fork/\(workspace.branch)")
        )
    }

    @Test("the explanations of a branch gone everywhere name no remote that may not have been asked")
    func goneExplanationsNameNoRemote() {
        for source in [RestoreSource.baseBranch, .gone] {
            let sentence = source.explanation(branch: "orchestrate")
            #expect(sentence.contains("remote of this project"))
            #expect(!sentence.contains("origin"))
        }
    }

    @Test("remotes are asked publish remote first, then the primary one, then the rest, configured ones only")
    func askingOrder() {
        #expect(RestoreSource.askingOrder(publish: "fork", configured: ["alpha", "fork", "origin"]) == ["fork", "origin", "alpha"])
        #expect(RestoreSource.askingOrder(publish: nil, configured: ["beta", "alpha"]) == ["alpha", "beta"])
        #expect(RestoreSource.askingOrder(publish: "https://someone@host/x.git", configured: ["origin"]) == ["origin"])
        #expect(RestoreSource.askingOrder(publish: nil, configured: []).isEmpty)
        #expect(RestoreSource.askingOrder(publish: nil, configured: ["-x", "origin"]) == ["origin"])
    }

    @Test("the refusal names the remote it could not reach, not the branch twice")
    func refusalDescription() {
        let refusal = WorkspaceRestoreRefusal.remoteUnreachable(branch: "orchestrate", remote: "origin")
        #expect(refusal.description == "the branch orchestrate could not be fetched from origin to confirm whether it is gone")
    }

    @Test("a branch cut again from the copy already fetched says it is that copy")
    func remoteBranchExplanation() {
        let sentence = RestoreSource.remoteBranch(ref: "refs/remotes/origin/orchestrate").explanation(branch: "orchestrate")
        #expect(sentence.contains("the copy of it last fetched from origin"))
        let upstream = RestoreSource.remoteBranch(ref: "refs/remotes/upstream/orchestrate").explanation(branch: "orchestrate")
        #expect(upstream.contains("last fetched from upstream"))
        let hidden = RestoreSource.remoteBranch(ref: "refs/remotes/someone@estuary/orchestrate").explanation(branch: "orchestrate")
        #expect(hidden.contains("last fetched from its remote"))
        let colon = RestoreSource.remoteBranch(ref: "refs/remotes/host:path/orchestrate").explanation(branch: "orchestrate")
        #expect(colon.contains("last fetched from its remote"))
        #expect(!sentence.contains("still has it"))
    }

    @Test("a branch that cannot be confirmed yet still offers Restore, so the owner can ask again")
    func unconfirmedOffersRestore() {
        #expect(RestoreSource.unconfirmed(remote: "origin").offersRestore)
        #expect(RestoreSource.localBranch.offersRestore)
        #expect(!RestoreSource.gone.offersRestore)
    }

    @Test("an unconfirmed branch cannot be rebuilt yet, and the explanation says to try again")
    func unconfirmedExplanation() {
        let source = RestoreSource.unconfirmed(remote: "origin")
        let sentence = source.explanation(branch: "orchestrate")
        #expect(!source.canRebuild)
        #expect(!source.isSettled)
        #expect(sentence.contains("could not fetch it from origin, so it cannot tell what the branch holds there"))
        #expect(sentence.contains("try again"))
        #expect(RestoreSource.gone.isSettled)
    }

    @Test("an archived workspace whose branch is gone is still refused, because restoring is not recreating")
    func archivedRestoreStillRefuses() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }

        try await manager.archive(workspace: workspace, repo: registered, deleteBranch: true)

        await #expect(throws: WorkspaceRestoreRefusal.self) {
            try await manager.restore(workspace: workspace, repo: registered)
        }
    }

    @Test("cutting from the base says so, and says nothing of work that cannot resume")
    func baseBranchExplanation() {
        let sentence = RestoreSource.baseBranch.explanation(branch: "orchestrate")
        #expect(RestoreSource.baseBranch.canRebuild)
        #expect(sentence.contains("orchestrate"))
        #expect(sentence.contains("new branch"))
        #expect(!sentence.contains("cannot be worked in again"))
    }
}
