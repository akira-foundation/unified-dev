import Foundation
@testable import Core

struct OpenPullRequestFixture {
    let repo: TempRepo
    let store: Store
    let workspace: Workspace

    init() async throws {
        repo = try await TempRepo()
        store = try makeTestStore("open-pull-request-gate")
        let row = try await store.upsert(Repo(name: "app", path: repo.path))
        workspace = try await store.upsert(Workspace(
            repoID: row.id, name: "valencia", branch: "fix/1-own", path: repo.path, baseBranch: "main"
        ))
        try await git(["remote", "add", "origin", "https://github.com/akira/app.git"])
        try await commit(on: "fix/1-own")
    }

    func commit(on branch: String) async throws {
        try await git(["checkout", "-q", "-b", branch, "main"])
        try repo.write("\(branch).txt", branch)
        try await repo.commit(branch)
    }

    func record() async throws -> WorkspacePullRequestRecord {
        try await store.pullRequestRecord(workspaceID: workspace.id)
    }

    func check(_ open: [(Int, String)]) async -> OpenPullRequestStanding {
        await answering(open) { await OpenPullRequestGate.check(workspace, store: store, maxAge: .zero) }
    }

    func checkOffline() async -> OpenPullRequestStanding {
        await offline { await OpenPullRequestGate.check(workspace, store: store, maxAge: .zero) }
    }

    func answering<Answer: Sendable>(
        _ open: [(Int, String)], _ work: @Sendable () async -> Answer
    ) async -> Answer {
        let rows = open.map { #"{"number":\#($0.0),"headRefName":"\#($0.1)"}"# }.joined(separator: ",")
        return await GitHub.$commandOverride.withValue({ _, _ in
            ShellResult(status: 0, stdout: "[\(rows)]", stderr: "")
        }) { await work() }
    }

    func offline<Answer: Sendable>(_ work: @Sendable () async -> Answer) async -> Answer {
        await GitHub.$commandOverride.withValue({ _, _ in
            ShellResult(status: 1, stdout: "", stderr: "error connecting to api.github.com")
        }) { await work() }
    }

    func git(_ arguments: [String]) async throws {
        try await Shell.check("git", arguments, cwd: repo.path)
    }

    func cleanUp() { repo.cleanUp() }
}
