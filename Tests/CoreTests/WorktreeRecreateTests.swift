import Testing
import Foundation
@testable import Core

@Suite("Recreating the folder of a live workspace", .tags(.git, .destructive), .scratchDirectory)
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
