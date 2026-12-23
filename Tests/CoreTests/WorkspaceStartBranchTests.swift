import Foundation
import Testing
@testable import Core

@Suite("The branch a start leaves behind when it does not finish", .tags(.git, .destructive), .scratchDirectory)
struct WorkspaceStartBranchTests {
    static let commitInTheNewWorktree = """
        git -c user.name=Hook -c user.email=hook@example.com commit -q --allow-empty -m 'made meanwhile'
        """

    @Test("a refused start from a remote branch takes back the local branch it created")
    func refusedRemoteStartRemovesItsBranch() async throws {
        let world = try await StartBranchWorld("start-remote")
        defer { world.cleanUp() }

        try await world.refusedStart(checkout: StartBranchWorld.remoteOnly)

        #expect(await world.tip(of: "review") == nil)
        #expect(await Git.revision(of: "refs/remotes/origin/review", in: world.clone.path) != nil)
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a refused start over a branch that was already local leaves it where it was", arguments: [true, false])
    func refusedStartKeepsAnExistingBranch(listedAsLocal: Bool) async throws {
        let world = try await StartBranchWorld("start-existing")
        defer { world.cleanUp() }
        try await Shell.check("git", ["branch", "review", "origin/review"], cwd: world.clone.path)
        let before = try #require(await world.tip(of: "review"))

        try await world.refusedStart(
            checkout: .branch(ExistingBranch(name: "review", isLocal: listedAsLocal))
        )

        #expect(await world.tip(of: "review") == before)
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a branch the start created is kept once it holds a commit the remote does not have")
    func refusedRemoteStartKeepsNewCommits() async throws {
        let world = try await StartBranchWorld("start-commits")
        defer { world.cleanUp() }
        try world.postCheckoutHook(Self.commitInTheNewWorktree)

        try await world.refusedStart(checkout: StartBranchWorld.remoteOnly)

        let subject = try await Shell.check("git", ["log", "-1", "--format=%s", "review"], cwd: world.clone.path)
        #expect(subject.trimmed == "made meanwhile")
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a branch cut for the start is kept once it holds a commit of its own")
    func refusedCutKeepsNewCommits() async throws {
        let world = try await StartBranchWorld("start-cut-commits")
        defer { world.cleanUp() }
        try world.postCheckoutHook(Self.commitInTheNewWorktree)
        let before = Set(try await Git.branches(of: world.clone.path))

        try await world.refusedStart(branch: "lead")

        let kept = Set(try await Git.branches(of: world.clone.path)).subtracting(before)
        let branch = try #require(kept.first)
        let subject = try await Shell.check("git", ["log", "-1", "--format=%s", branch], cwd: world.clone.path)
        #expect(kept.count == 1)
        #expect(subject.trimmed == "made meanwhile")
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a branch cut from local work that was never pushed is removed, and that work stays")
    func refusedCutFromUnpushedBaseRemovesItsBranch() async throws {
        let world = try await StartBranchWorld("start-unpushed-base")
        defer { world.cleanUp() }
        try await Shell.check("git", ["checkout", "-q", "-b", "local-base"], cwd: world.clone.path)
        try world.clone.write("local.txt", "never pushed\n")
        try await world.clone.commit("never pushed")
        try await Shell.check("git", ["checkout", "-q", "main"], cwd: world.clone.path)
        let before = Set(try await Git.branches(of: world.clone.path))

        try await world.refusedStart(branch: "lead", baseBranch: "local-base")

        #expect(Set(try await Git.branches(of: world.clone.path)) == before)
    }

    @Test("a start that cannot copy its files takes back the branch and the worktree", arguments: [
        StartBranchWorld.remoteOnly, nil,
    ])
    func failedCopyRemovesTheBranch(checkout: WorkspaceCheckout?) async throws {
        let world = try await StartBranchWorld("start-copy")
        defer { world.cleanUp() }
        try world.clone.write(".unifieddev/settings.toml", "files_to_copy = [\"secret.key\"]\n")
        try world.clone.write("secret.key", "unreadable\n")
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o000], ofItemAtPath: world.clone.path + "/secret.key"
        )
        let before = Set(try await Git.branches(of: world.clone.path))

        await world.failedStart(checkout)

        #expect(Set(try await Git.branches(of: world.clone.path)) == before)
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a hook that fails while the worktree is added leaves neither branch nor worktree")
    func failedWorktreeRemovesTheBranch() async throws {
        let world = try await StartBranchWorld("start-hook")
        defer { world.cleanUp() }
        try world.postCheckoutHook("exit 1")

        await world.failedStart(StartBranchWorld.remoteOnly)

        #expect(await world.tip(of: "review") == nil)
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a checkout git gives up on, such as a missing LFS filter, leaves neither branch nor worktree", arguments: [
        StartBranchWorld.remoteOnly, nil,
    ])
    func failedCheckoutRemovesTheBranch(checkout: WorkspaceCheckout?) async throws {
        let world = try await StartBranchWorld("start-filter")
        defer { world.cleanUp() }
        try await world.failEveryCheckout()
        let before = Set(try await Git.branches(of: world.clone.path))

        await world.failedStart(checkout)

        #expect(Set(try await Git.branches(of: world.clone.path)) == before)
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a hook that fails over a branch that was already local leaves the branch")
    func failedWorktreeKeepsAnExistingBranch() async throws {
        let world = try await StartBranchWorld("start-hook-existing")
        defer { world.cleanUp() }
        try await Shell.check("git", ["branch", "review", "origin/review"], cwd: world.clone.path)
        let before = try #require(await world.tip(of: "review"))
        try world.postCheckoutHook("exit 1")

        await world.failedStart(StartBranchWorld.remoteOnly)

        #expect(await world.tip(of: "review") == before)
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a start whose chat cannot be saved leaves no row, branch or worktree")
    func failedChatRemovesTheStart() async throws {
        let world = try await StartBranchWorld("start-chat")
        defer { world.cleanUp() }
        try world.refuseEveryChat()

        await world.failedStart(StartBranchWorld.remoteOnly)

        #expect(await world.tip(of: "review") == nil)
        #expect(try await world.store.workspaces().map(\.id) == [world.rival.id])
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a refused start from a fork's pull request takes back the branch it fetched")
    func refusedPullRequestRemovesItsBranch() async throws {
        let world = try await StartBranchWorld("start-pull-request")
        defer { world.cleanUp() }
        try await world.movePullRequestAhead()

        try await world.withPullRequestTool {
            try await world.refusedStart(checkout: StartBranchWorld.pullRequest)
        }

        try await world.expectPullRequestWasFetched()
        #expect(await world.tip(of: "review") == nil)
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a pull request checkout that fails after its fetch takes back the branch")
    func failedPullRequestRemovesItsBranch() async throws {
        let world = try await StartBranchWorld("start-pull-request-failure")
        defer { world.cleanUp() }
        try await world.movePullRequestAhead()

        try await world.withPullRequestTool(exiting: 1) {
            await world.failedStart(StartBranchWorld.pullRequest)
        }

        try await world.expectPullRequestWasFetched()
        #expect(await world.tip(of: "review") == nil)
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a pull request branch is kept once it holds a commit the pull request does not have")
    func refusedPullRequestKeepsNewCommits() async throws {
        let world = try await StartBranchWorld("start-pull-request-commits")
        defer { world.cleanUp() }
        try await world.movePullRequestAhead()
        try world.postCheckoutHook("[ \"$(git symbolic-ref -q --short HEAD)\" = review ] || exit 0\n" + Self.commitInTheNewWorktree)

        try await world.withPullRequestTool {
            try await world.refusedStart(checkout: StartBranchWorld.pullRequest)
        }

        let subject = try await Shell.check("git", ["log", "-1", "--format=%s", "review"], cwd: world.clone.path)
        #expect(subject.trimmed == "made meanwhile")
        try await world.expectOnlyTheRivalsWorktree()
    }

    @Test("a branch somebody else creates just before the start does is not the start's to delete")
    func rivalBranchIsKept() async throws {
        let world = try await StartBranchWorld("start-rival-branch")
        defer { world.cleanUp() }

        try await world.withBranchTakenDuringTheStart {
            await world.failedStart(StartBranchWorld.remoteOnly)
        }

        #expect(await world.tip(of: "review") != nil)
        try await world.expectOnlyTheRivalsWorktree()
    }
}
