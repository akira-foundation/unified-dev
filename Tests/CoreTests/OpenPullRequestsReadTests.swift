import Testing
import Foundation
@testable import Core

@Suite("Asking a project which pull requests are open", .tags(.persistence), .scratchDirectory)
struct OpenPullRequestsReadTests {
    @Test("a GitHub host nobody is signed in to is unchecked, and a host that is no service archives as before")
    func unknownHost() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        let stderr = "none of the git remotes configured for this repository point to a known GitHub host."
        for (host, expected) in [("github.acme.com", OpenPullRequestStanding.unchecked), ("gitlab.com", .clear)] {
            try await fixture.git(["remote", "set-url", "origin", "https://\(host)/akira/app.git"])
            let standing = await GitHub.$commandOverride.withValue({ _, _ in
                ShellResult(status: 1, stdout: "", stderr: stderr)
            }) { await OpenPullRequestGate.check(fixture.workspace, store: fixture.store, maxAge: .zero) }
            #expect(standing == expected)
        }
    }

    @Test("when the service does not answer the last known state decides")
    func offline() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        #expect(await fixture.checkOffline() == .unchecked)
        _ = await fixture.check([(1, "fix/1-own")])
        #expect(await fixture.checkOffline() == .lastSeenOpen([1]))
        _ = await fixture.check([])
        #expect(await fixture.checkOffline() == .unchecked)
    }

    @Test("a project with no remote archives without asking anybody")
    func noRemote() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await fixture.git(["remote", "remove", "origin"])
        #expect(await fixture.checkOffline() == .clear)
    }

    @Test("a project whose remote is taken away stops holding what was seen open")
    func remoteTakenAway() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        #expect(await fixture.check([(1, "fix/1-own")]) == .open([1]))
        try await fixture.git(["remote", "remove", "origin"])
        #expect(await fixture.checkOffline() == .clear)
        #expect(try await fixture.record().isEmpty)
    }

    @Test("a project folder that is not there keeps what was last seen open")
    func missingProjectFolder() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        let elsewhere = TestScratch.unique("unmounted")
        let open = [OpenPullRequest(number: 12, branch: "fix/1-own")]
        #expect(await OpenPullRequestGate.check(
            [fixture.workspace], repoPath: elsewhere, store: fixture.store, maxAge: .zero
        )[fixture.workspace.id] == .clear)
        try await fixture.store.updatePullRequestRecord(workspaceID: fixture.workspace.id) {
            $0.adopt(open, ownBranch: "fix/1-own")
        }
        #expect(await OpenPullRequestGate.check(
            [fixture.workspace], repoPath: elsewhere, store: fixture.store, maxAge: .zero
        )[fixture.workspace.id] == .lastSeenOpen([12]))
        #expect(try await fixture.record().open == [12])
    }

    @Test("a worktree whose history cannot be read is unchecked, never clear")
    func unreadableHistory() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        let worktree = TestScratch.unique("not-a-worktree")
        try FileManager.default.createDirectory(atPath: worktree, withIntermediateDirectories: true)
        var row = fixture.workspace
        row.path = worktree
        let broken = row
        let standing = await fixture.answering([(2, "fix/2-side")]) {
            await OpenPullRequestGate.check(broken, store: fixture.store, maxAge: .zero)
        }
        #expect(standing == .unchecked)
    }

    @Test("GitHub's answer carries the fork and the head commit")
    func gitHubPayload() throws {
        let json = """
            [{"number":1,"headRefName":"fix/a","headRefOid":"abc","isCrossRepository":false},
             {"number":2,"headRefName":"fix/a","headRefOid":"def","isCrossRepository":true,
              "headRepository":{"name":"App"},"headRepositoryOwner":{"login":"Someone"}},
             {"number":3,"headRefName":"fix/a","isCrossRepository":true}]
            """
        let found = try JSONDecoder().decode([OpenPullRequestPayload].self, from: Data(json.utf8)).map(\.pullRequest)
        #expect(found == [
            OpenPullRequest(number: 1, branch: "fix/a", headCommit: "abc"),
            OpenPullRequest(
                number: 2, branch: "fix/a", headCommit: "def",
                forkRepository: PullRequestHead.repositoryKey(owner: "Someone", name: "App")
            ),
            OpenPullRequest(number: 3, branch: "fix/a", forkRepository: ""),
        ])
        #expect(found[1].forkRepository != nil)
        for field in ["headRefOid", "isCrossRepository", "headRepository", "headRepositoryOwner"] {
            #expect(OpenPullRequestPayload.fields.split(separator: ",").contains(Substring(field)))
        }
    }

    @Test("a short hash names the commit it abbreviates, and a shorter one names nothing")
    func shortHash() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        let head = try await Shell.check("git", ["rev-parse", "HEAD"], cwd: fixture.repo.path)
            .stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(await MergeArchiveInFlightRead.present([String(head.prefix(12))], in: fixture.repo.path) == [head])
        #expect(await MergeArchiveInFlightRead.present([String(head.prefix(7))], in: fixture.repo.path).isEmpty)
    }

    @Test("Bitbucket's open pull requests are read page by page and hold the workspace the same way")
    func bitbucket() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await fixture.git(["remote", "set-url", "origin", "git@bitbucket.org:akira/app.git"])
        let pages = [
            #"{"values":[{"id":9,"state":"OPEN","source":{"branch":{"name":"feat/theirs"}}}],"next":"more"}"#,
            #"{"values":[{"id":1,"state":"OPEN","source":{"branch":{"name":"fix/1-own"}}}]}"#,
        ]
        let standing = await Forge.$remoteOverride.withValue({ _ in "git@bitbucket.org:akira/app.git" }) {
            await Bitbucket.$commandOverride.withValue({ arguments, _ in
                if arguments.first == "auth" {
                    return ShellResult(status: 0, stdout: BitbucketReadingTests.signedIn, stderr: "")
                }
                let page = arguments.contains("page=2") ? 1 : 0
                return ShellResult(status: 0, stdout: pages[page], stderr: "")
            }) {
                await OpenPullRequestGate.check(fixture.workspace, store: fixture.store, maxAge: .zero)
            }
        }
        #expect(standing == .open([1]))
    }
}
