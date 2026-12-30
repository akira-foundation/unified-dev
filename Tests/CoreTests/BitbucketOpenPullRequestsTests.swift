import Foundation
import Synchronization
import Testing
@testable import Core

@Suite("Every open pull request on Bitbucket", .tags(.persistence), .scratchDirectory)
struct BitbucketOpenPullRequestsTests {
    private static let remote = "git@bitbucket.org:akira/app.git"

    private func row(_ id: Int, _ branch: String, from repository: String = "akira/app") -> String {
        """
        {"id":\(id),"state":"OPEN","source":{"branch":{"name":"\(branch)"},"commit":{"hash":"c\(id)"},
         "repository":{"full_name":"\(repository)"}},"destination":{"repository":{"full_name":"akira/app"}}}
        """
    }

    private func page(_ rows: [String], more: Bool) -> ShellResult {
        ShellResult(
            status: 0, stdout: #"{"values":[\#(rows.joined(separator: ","))]\#(more ? #","next":"more""# : "")}"#, stderr: ""
        )
    }

    private func answering<Answer: Sendable>(
        _ answer: @escaping @Sendable (_ page: Int, _ arguments: [String]) -> ShellResult,
        _ work: @Sendable () async throws -> Answer
    ) async rethrows -> Answer {
        try await Forge.$remoteOverride.withValue({ _ in Self.remote }) {
            try await Bitbucket.$commandOverride.withValue({ arguments, _ in
                if arguments.first == "auth" {
                    return ShellResult(status: 0, stdout: BitbucketReadingTests.signedIn, stderr: "")
                }
                let asked = arguments.first { $0.hasPrefix("page=") }.flatMap { Int($0.dropFirst(5)) }
                return answer(asked ?? 0, arguments)
            }) { try await work() }
        }
    }

    @Test("three pages are asked for in order, for open pull requests only, and all of them are kept")
    func everyPage() async throws {
        let asked = Mutex<[[String]]>([])
        let pages = [
            page([row(1, "fix/a"), row(2, "fix/b")], more: true), page([row(3, "fix/c")], more: true),
            page([row(4, "fix/d")], more: false),
        ]
        let found = try await answering({ number, arguments in
            asked.withLock { $0.append(arguments) }
            return pages[number - 1]
        }) { try await Bitbucket.everyOpenPullRequest(repoPath: "/tmp/app") }

        #expect(found == [
            OpenPullRequest(number: 1, branch: "fix/a", headCommit: "c1"),
            OpenPullRequest(number: 2, branch: "fix/b", headCommit: "c2"),
            OpenPullRequest(number: 3, branch: "fix/c", headCommit: "c3"),
            OpenPullRequest(number: 4, branch: "fix/d", headCommit: "c4"),
        ])
        let calls = asked.withLock { $0 }
        #expect(calls.map { $0.first { $0.hasPrefix("page=") } } == ["page=1", "page=2", "page=3"])
        #expect(calls.allSatisfy { $0.contains("state=OPEN") && $0.contains("pagelen=50") })
    }

    @Test("a pull request from a fork names it, so a branch of the same name here is not held by it")
    func forks() async throws {
        let rows = [row(1, "fix/a"), row(2, "fix/a", from: "Someone/App")]
        let answer = page(rows, more: false)
        let found = try await answering({ _, _ in answer }) {
            try await Bitbucket.everyOpenPullRequest(repoPath: "/tmp/app")
        }
        #expect(found.map(\.forkRepository) == [nil, "someone/app"])
    }

    @Test("a later page that fails leaves the archive unchecked, not decided on the first page")
    func laterPageFails() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await fixture.git(["remote", "set-url", "origin", Self.remote])
        let first = page([row(9, "feat/theirs")], more: true)
        let standing = await answering({ number, _ in
            number == 1 ? first : ShellResult(status: 1, stdout: "", stderr: "502 Bad Gateway")
        }) { await OpenPullRequestGate.check(fixture.workspace, store: fixture.store, maxAge: .zero) }
        #expect(standing == .unchecked)
    }

    @Test("a list that never ends is refused rather than cut short")
    func neverEnds() async throws {
        let calls = Mutex(0)
        let endless = page([row(9, "feat/theirs")], more: true)
        await #expect(throws: GitHubReadFailure.self) {
            try await answering({ _, _ in
                calls.withLock { $0 += 1 }
                return endless
            }) { try await Bitbucket.everyOpenPullRequest(repoPath: "/tmp/app") }
        }
        #expect(calls.withLock { $0 } == 20)
    }
}
