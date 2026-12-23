import Foundation
import Testing
@testable import Core

struct StartBranchWorld {
    static let branch = "review"
    static let remoteOnly = WorkspaceCheckout.branch(ExistingBranch(name: branch, isLocal: false))
    static let pullRequest = WorkspaceCheckout.pullRequest(PullRequestListing(
        number: 7, title: "Review", headRefName: branch, baseRefName: "main",
        isCrossRepository: true, headRepositoryOwner: "guest"
    ))

    let upstream: TempRepo
    let clone: TempRepo
    let store: Store
    let manager: WorkspaceManager
    let project: Repo
    let rival: Workspace

    private let database: SQLiteDatabase
    private let fetchedPullRequest = TestScratch.unique("fetched-pull-request")

    init(_ label: String) async throws {
        upstream = try await TempRepo()
        try await Shell.check("git", ["checkout", "-q", "-b", Self.branch], cwd: upstream.path)
        try upstream.write("review.txt", "from the remote\n")
        try await upstream.commit("work on the remote")
        try await Shell.check("git", ["checkout", "-q", "main"], cwd: upstream.path)
        clone = try await TempRepo.clone(of: upstream, named: "unifieddev-git")

        let path = TestScratch.unique(label) + ".sqlite"
        store = try Store(path: path)
        database = try SQLiteDatabase(path: path)
        manager = WorkspaceManager(store: store)
        project = try await manager.addRepository(at: clone.path)
        rival = try await manager.start(WorkspaceStartRequest(
            repo: project, prompt: "Other work", origin: .user, opensSession: false
        )).workspace
    }

    func cleanUp() {
        clone.cleanUp()
        upstream.cleanUp()
    }

    func refuseEveryChat() throws {
        try database.run("""
            CREATE TRIGGER no_chat BEFORE INSERT ON sessions
            BEGIN SELECT RAISE(ABORT, 'no chat today'); END
            """)
    }

    func postCheckoutHook(_ body: String) throws {
        let hook = clone.path + "/.git/hooks/post-checkout"
        try FileManager.default.createDirectory(
            atPath: clone.path + "/.git/hooks", withIntermediateDirectories: true
        )
        try Self.writeScript(body, to: hook)
    }

    func failEveryCheckout() async throws {
        try FileManager.default.createDirectory(atPath: clone.path + "/.git/info", withIntermediateDirectories: true)
        try "* filter=missing\n".write(
            toFile: clone.path + "/.git/info/attributes", atomically: true, encoding: .utf8
        )
        try await Shell.check("git", ["config", "filter.missing.smudge", "false"], cwd: clone.path)
        try await Shell.check("git", ["config", "filter.missing.required", "true"], cwd: clone.path)
    }

    func movePullRequestAhead() async throws {
        try await Shell.check("git", ["checkout", "-q", "-b", "guest-work"], cwd: upstream.path)
        try upstream.write("guest.txt", "from a fork\n")
        try await upstream.commit("work from a fork")
        try await Shell.check("git", ["update-ref", "refs/pull/7/head", "guest-work"], cwd: upstream.path)
        try await Shell.check("git", ["checkout", "-q", "main"], cwd: upstream.path)
        try await Shell.check("git", ["branch", "-D", "guest-work"], cwd: upstream.path)
    }

    func refusedStart(
        checkout: WorkspaceCheckout? = nil, branch: String? = nil, baseBranch: String? = nil
    ) async throws {
        let id = WorkspaceID.new()
        try rivalLeadsOnceStarted(id)
        let error = await #expect(throws: WorkspaceError.self) {
            try await manager.start(WorkspaceStartRequest(
                id: id, repo: project, prompt: "Lead the work", origin: .user,
                baseBranch: baseBranch, branch: branch, checkout: checkout, orchestrates: true
            ))
        }
        guard case .orchestratorRefused = error else {
            Issue.record("The start failed before it could be refused: \(String(describing: error))")
            return
        }
        #expect(try await store.workspace(id: id) == nil)
    }

    func failedStart(_ checkout: WorkspaceCheckout? = nil) async {
        await #expect(throws: (any Error).self) {
            try await manager.start(WorkspaceStartRequest(
                repo: project, prompt: "Some work", origin: .user, checkout: checkout
            ))
        }
    }

    func tip(of branch: String) async -> String? {
        await Git.revision(of: "refs/heads/\(branch)", in: clone.path)
    }

    func expectOnlyTheRivalsWorktree() async throws {
        let worktrees = try await Git.worktrees(of: clone.path)
        #expect(Set(worktrees.map(\.branch)) == ["main", rival.branch])
        #expect(worktrees.count == 2)
    }

    func withPullRequestTool<T: Sendable>(
        exiting status: Int = 0, _ work: @Sendable () async throws -> T
    ) async throws -> T {
        let tool = TestScratch.unique("fake-gh")
        try Self.writeScript(
            """
            git fetch -q '\(upstream.path)' "refs/pull/$3/head:$5" && git checkout -q "$5" || exit 97
            git rev-parse "$5" > '\(fetchedPullRequest)'
            exit \(status)
            """,
            to: tool
        )
        let git = try #require(Shell.which("git"))
        return try await Shell.$executableLookup.withValue({ $0 == "gh" ? tool : git }) {
            try await work()
        }
    }

    func expectPullRequestWasFetched() async throws {
        let fetched = try String(contentsOfFile: fetchedPullRequest, encoding: .utf8)
        let head = await Git.revision(of: "refs/pull/7/head", in: upstream.path)
        #expect(fetched.trimmingCharacters(in: .newlines) == head)
    }

    func withBranchTakenDuringTheStart<T: Sendable>(_ work: @Sendable () async throws -> T) async throws -> T {
        let git = try #require(Shell.which("git"))
        let wrapper = TestScratch.unique("git-with-a-rival")
        try Self.writeScript(
            """
            case "$*" in *"branch --track"*) '\(git)' branch \(Self.branch) origin/\(Self.branch) ;; esac
            exec '\(git)' "$@"
            """,
            to: wrapper
        )
        return try await Shell.$executableLookup.withValue({ _ in wrapper }) { try await work() }
    }

    private func rivalLeadsOnceStarted(_ id: WorkspaceID) throws {
        try database.run("""
            CREATE TRIGGER rival_leads AFTER INSERT ON workspaces WHEN NEW.id = '\(id.rawValue)'
            BEGIN UPDATE workspaces SET is_orchestrator = 1 WHERE id = '\(rival.id.rawValue)'; END
            """)
    }

    private static func writeScript(_ body: String, to path: String) throws {
        try "#!/bin/sh\n\(body)\n".write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
    }
}
