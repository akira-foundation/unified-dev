import Foundation
import Testing
@testable import Core

@Suite("An archive loses only what its confirmation showed", .tags(.git, .destructive), .scratchDirectory)
struct ArchiveShownLossTests {
    private static let plan = "docs/superpowers/plans/canvas.md"
    private static let countsItsRuns = "echo ran >> \"$UD_ROOT_PATH/.script-ran\""

    private func makeWorkspace(script: String = "") async throws -> (TempRepo, Repo, WorkspaceManager, Workspace) {
        let repo = try await TempRepo()
        try repo.write(".gitignore", ".conductor/\ndocs/superpowers/\n.env\n.script-ran\n")
        try await repo.commit("ignore the plans")
        if !script.isEmpty {
            try repo.write(".conductor/settings.toml", "[scripts]\narchive = '''\n\(script)\n'''\n")
        }
        let manager = WorkspaceManager(store: try makeTestStore("shown-loss"))
        let registered = try await manager.addRepository(at: repo.path)
        let workspace = try await manager.createWorkspace(repo: registered, prompt: "Do the thing")
        return (repo, registered, manager, workspace)
    }

    private func mergeTwoSideCommits(in workspace: Workspace) async throws -> (tip: String, first: String, second: String) {
        let worktree = TempRepo(existing: workspace.path)
        let start = try await Git.headSHA(of: workspace.path)
        var sides: [String] = []
        for name in ["first", "second"] {
            try await Shell.check("git", ["checkout", "-q", "--detach", start], cwd: workspace.path)
            try worktree.write("\(name).txt", "\(name)\n")
            try await worktree.commit(name)
            sides.append(try await Git.headSHA(of: workspace.path))
        }
        try await Shell.check("git", ["checkout", "-q", workspace.branch], cwd: workspace.path)
        try await Shell.check(
            "git", ["-c", "commit.gpgsign=false", "merge", "-q", "--no-ff", "-m", "both"] + sides, cwd: workspace.path
        )
        return (try await Git.headSHA(of: workspace.path), sides[0], sides[1])
    }

    @Test("a script that deletes the plans runs after they were kept", arguments: [false, true])
    func scriptDeletingThePlans(force: Bool) async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace(script: "rm -rf docs/superpowers")
        defer { repo.cleanUp() }
        try TempRepo(existing: workspace.path).write(Self.plan, "the plan\n")

        try await manager.archive(workspace: workspace, repo: registered, deleteBranch: false, force: force)

        #expect(repo.read(Self.plan) == "the plan\n")
    }

    @Test("a plan the script rewrites stops the archive with both versions on disk", arguments: [false, true])
    func scriptRewritingAPlan(force: Bool) async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace(script: "echo rewritten > \(Self.plan)")
        defer { repo.cleanUp() }
        let worktree = TempRepo(existing: workspace.path)
        try worktree.write(Self.plan, "the plan\n")

        let failure = await #expect(throws: WorkspaceError.self) {
            try await manager.archive(workspace: workspace, repo: registered, deleteBranch: false, force: force)
        }

        guard case .unsafeToArchive(let fresh)? = failure else {
            Issue.record("the archive did not ask again")
            return
        }
        #expect(fresh.modifiedIgnoredFiles == [Self.plan])
        #expect(repo.read(Self.plan) == "the plan\n")
        #expect(worktree.read(Self.plan) == "rewritten\n")
        #expect(try await manager.store.workspace(id: workspace.id)?.state == .active)
    }

    @Test("as many commits as were shown, but not the same ones, keep the branch")
    func swappedCommitsKeepTheBranch() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace(script: """
        git branch -q holds-first "HEAD^2"
        git branch -q -D holds-second
        """)
        defer { repo.cleanUp() }
        let commits = try await mergeTwoSideCommits(in: workspace)
        try await Shell.check("git", ["branch", "holds-second", commits.second], cwd: repo.path)

        let kept = try await manager.archive(
            workspace: workspace, repo: registered, deleteBranch: true, force: true
        )

        #expect(await Git.revision(of: "refs/heads/\(workspace.branch)", in: repo.path) == commits.tip)
        #expect(kept == ArchiveKeptBranch(branch: workspace.branch, commitsNowhereElse: 2))
    }

    @Test("a plan that collides after the question stops the archive before the script runs")
    func collisionAfterTheQuestion() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace(script: Self.countsItsRuns)
        defer { repo.cleanUp() }
        let worktree = TempRepo(existing: workspace.path)
        try worktree.write("notes.txt", "shown\n")
        let shown = try await manager.safetyReport(workspace: workspace, repo: registered)
        try repo.write(Self.plan, "the original\n")
        try worktree.write(Self.plan, "never shown\n")

        let failure = await #expect(throws: WorkspaceError.self) {
            try await manager.archive(
                workspace: workspace, repo: registered, deleteBranch: false, force: true, shown: shown
            )
        }

        guard case .unsafeToArchive(let fresh)? = failure else {
            Issue.record("the archive did not ask again")
            return
        }
        #expect(fresh.modifiedIgnoredFiles == [Self.plan])
        #expect(!repo.exists(".script-ran"))
        #expect(worktree.read(Self.plan) == "never shown\n")
        #expect(repo.read(Self.plan) == "the original\n")

        try await manager.archive(
            workspace: workspace, repo: registered, deleteBranch: false, force: true, shown: fresh
        )
        #expect(!FileManager.default.fileExists(atPath: workspace.path))
        #expect(repo.read(Self.plan) == "the original\n")
    }

    @Test("a commit swapped for another after the question stops the archive before the script runs")
    func swappedCommitsAfterTheQuestion() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace(script: Self.countsItsRuns)
        defer { repo.cleanUp() }
        let commits = try await mergeTwoSideCommits(in: workspace)
        try await Shell.check("git", ["branch", "holds-second", commits.second], cwd: repo.path)
        let shown = try await manager.safetyReport(workspace: workspace, repo: registered)
        #expect(shown.unpushedSHAs == [commits.tip, commits.first])
        try await Shell.check("git", ["branch", "holds-first", commits.first], cwd: repo.path)
        try await Shell.check("git", ["branch", "-q", "-D", "holds-second"], cwd: repo.path)

        let failure = await #expect(throws: WorkspaceError.self) {
            try await manager.archive(
                workspace: workspace, repo: registered, deleteBranch: true, force: true, shown: shown
            )
        }

        guard case .unsafeToArchive(let fresh)? = failure else {
            Issue.record("the archive did not ask again")
            return
        }
        #expect(fresh.unpushedCommits == shown.unpushedCommits)
        #expect(fresh.unpushedSHAs == [commits.tip, commits.second])
        #expect(!repo.exists(".script-ran"))
        #expect(await Git.revision(of: "refs/heads/\(workspace.branch)", in: repo.path) == commits.tip)
    }

    @Test("work the script leaves behind stops a confirmed archive until it is shown")
    func workWrittenByTheScript() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace(script: "echo late > late.txt")
        defer { repo.cleanUp() }
        let worktree = TempRepo(existing: workspace.path)
        try worktree.write("notes.txt", "shown\n")
        let shown = try await manager.safetyReport(workspace: workspace, repo: registered)

        let failure = await #expect(throws: WorkspaceError.self) {
            try await manager.archive(
                workspace: workspace, repo: registered, deleteBranch: false, force: true, shown: shown
            )
        }

        guard case .unsafeToArchive(let fresh)? = failure else {
            Issue.record("the archive did not ask again")
            return
        }
        #expect(fresh.untrackedFiles == ["late.txt", "notes.txt"])
        #expect(worktree.read("late.txt") == "late\n")

        try await manager.archive(
            workspace: workspace, repo: registered, deleteBranch: false, force: true, shown: fresh
        )
        #expect(try await manager.store.workspace(id: workspace.id)?.state == .archived)
    }

    @Test("a detached commit swapped for another is not the one that was shown")
    func swappedDetachedCommits() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        let worktree = TempRepo(existing: workspace.path)
        let start = try await Git.headSHA(of: workspace.path)
        var reports: [WorkspaceSafetyReport] = []
        for name in ["first", "second"] {
            try await Shell.check("git", ["checkout", "-q", "--detach", start], cwd: workspace.path)
            try worktree.write("\(name).txt", "\(name)\n")
            try await worktree.commit(name)
            reports.append(try await manager.safetyReport(workspace: workspace, repo: registered))
        }
        #expect(reports.map(\.detachedCommits) == [1, 1])

        await #expect(throws: WorkspaceError.self) {
            try await manager.archive(
                workspace: workspace, repo: registered, deleteBranch: false, force: true, shown: reports[0]
            )
        }
        #expect(worktree.exists("second.txt"))
    }

    @Test("a workspace that can no longer be checked is not archived on what was shown before")
    func uncheckableAfterTheQuestion() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace(script: Self.countsItsRuns)
        defer { repo.cleanUp() }
        let shown = try await manager.safetyReport(workspace: workspace, repo: registered)
        let uncheckable = workspace.with { $0.branch = "-not-a-branch" }

        await #expect(throws: (any Error).self) {
            try await manager.archive(
                workspace: uncheckable, repo: registered, deleteBranch: false, force: true, shown: shown
            )
        }
        #expect(!repo.exists(".script-ran"))
        #expect(FileManager.default.fileExists(atPath: workspace.path))
        #expect(try await manager.store.workspace(id: workspace.id)?.state == .active)
    }

    @Test("confirming what the script left behind does not run the script again")
    func confirmingAfterTheScript() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace(
            script: Self.countsItsRuns + "\necho left > \"left-$(uuidgen).txt\""
        )
        defer { repo.cleanUp() }

        let failure = await #expect(throws: WorkspaceError.self) {
            try await manager.archive(
                workspace: workspace, repo: registered, deleteBranch: false, force: true, shown: WorkspaceSafetyReport()
            )
        }
        guard case .unsafeToArchive(let fresh)? = failure else {
            Issue.record("the archive did not ask again")
            return
        }
        try await manager.archive(
            workspace: workspace, repo: registered, deleteBranch: false, force: true, shown: fresh
        )

        #expect(repo.read(".script-ran") == "ran\n")
        #expect(!FileManager.default.fileExists(atPath: workspace.path))
    }

    @Test("an ignored file the script writes stops an archive nobody was asked about")
    func ignoredFileWrittenByTheScript() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace(script: "echo KEY=1 > .env")
        defer { repo.cleanUp() }

        let failure = await #expect(throws: WorkspaceError.self) {
            try await manager.archive(workspace: workspace, repo: registered, deleteBranch: false)
        }

        guard case .unsafeToArchive(let fresh)? = failure else {
            Issue.record("the archive did not ask")
            return
        }
        #expect(fresh.modifiedIgnoredFiles == [".env"])
        #expect(TempRepo(existing: workspace.path).read(".env") == "KEY=1\n")
    }

    @Test("a commit the script makes after a merged pull request keeps the branch")
    func lateCommitAfterAMergedPullRequest() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace(script: """
        echo late > late.txt
        git add late.txt
        git -c commit.gpgsign=false commit -q -m "late commit"
        """)
        defer { repo.cleanUp() }
        let worktree = TempRepo(existing: workspace.path)
        try worktree.write("feature.txt", "merged\n")
        try await worktree.commit("the feature")
        let head = try await Git.headSHA(of: workspace.path)

        let kept = try await manager.archive(
            workspace: workspace, repo: registered, deleteBranch: true, mergedPullRequestHead: head
        )

        #expect(kept == ArchiveKeptBranch(branch: workspace.branch, commitsNowhereElse: 1))
    }

    @Test("a remote-tracking ref whose branch the script deleted on the server holds nothing")
    func branchDeletedOnTheServer() async throws {
        let remote = TestScratch.unique("unifieddev-remote") + ".git"
        let (repo, registered, manager, workspace) = try await makeWorkspace(script: """
        branch="$(git rev-parse --abbrev-ref HEAD)"
        git --git-dir "\(remote)" branch -q -D "$branch"
        """)
        defer { repo.cleanUp() }
        try await Shell.check("git", ["init", "-q", "--bare", remote])
        try await Shell.check("git", ["remote", "add", "origin", remote], cwd: repo.path)
        let worktree = TempRepo(existing: workspace.path)
        try worktree.write("feature.txt", "pushed\n")
        try await worktree.commit("the feature")
        try await GitHub.push(worktree: workspace.path, branch: workspace.branch, setUpstream: true)
        let tip = try await Git.headSHA(of: workspace.path)

        try await manager.archive(workspace: workspace, repo: registered, deleteBranch: true)

        #expect(await Git.revision(of: "refs/heads/\(workspace.branch)", in: repo.path) == tip)
    }

    @Test("one shown plan does not excuse another")
    func onePlanShownAndTwoColliding() async throws {
        let (repo, _, _, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        let worktree = TempRepo(existing: workspace.path)
        let other = "docs/superpowers/plans/other.md"
        for plan in [Self.plan, other] {
            try repo.write(plan, "the original\n")
            try worktree.write(plan, "the worktree's\n")
        }
        func keeps(showing paths: [String]) async throws -> Bool {
            try await AgentPlans.keep(worktree: workspace.path, repo: repo.path, under: ArchiveConsent(
                shown: WorkspaceSafetyReport(modifiedIgnoredFiles: paths),
                deletingBranch: false, isPullRequestMerged: false
            ))
        }

        let oneShown = try await keeps(showing: [Self.plan])
        let bothShown = try await keeps(showing: [Self.plan, other])
        #expect(!oneShown)
        #expect(bothShown)
    }

    @Test("a repository among the plans that the main checkout has too is no loss")
    func identicalRepositoryAmongThePlans() async throws {
        let (repo, registered, manager, workspace) = try await makeWorkspace()
        defer { repo.cleanUp() }
        let nested = "docs/superpowers/reference"
        try TempRepo(existing: workspace.path).write("\(nested)/notes.md", "notes\n")
        let here = (workspace.path as NSString).appendingPathComponent(nested)
        try await Shell.check("git", ["init", "-q", here])
        try repo.write("docs/superpowers/keep.md", "keep\n")
        try FileManager.default.copyItem(
            atPath: here, toPath: (repo.path as NSString).appendingPathComponent(nested)
        )

        try await manager.archive(workspace: workspace, repo: registered, deleteBranch: false)

        #expect(try await manager.store.workspace(id: workspace.id)?.state == .archived)
    }

    @Test("a branch goes only with commits that were shown")
    func consentToDeleteTheBranch() {
        var shown = WorkspaceSafetyReport(unpushedCommits: 2)
        shown.unpushedSHAs = ["first", "second"]
        let consent = ArchiveConsent(shown: shown, deletingBranch: true, isPullRequestMerged: false)
        let unchecked = ArchiveConsent(shown: nil, deletingBranch: true, isPullRequestMerged: false)

        #expect(consent.coversDeletingBranch(losing: []))
        #expect(consent.coversDeletingBranch(losing: ["first", "second"]))
        #expect(!consent.coversDeletingBranch(losing: ["first", "third"]))
        #expect(!consent.coversDeletingBranch(losing: nil))
        #expect(unchecked.coversDeletingBranch(losing: []))
        #expect(!unchecked.coversDeletingBranch(losing: ["first"]))
    }
}
