import Foundation
import Testing
@testable import Core

@Suite("PullRequestProvenance edges", .scratchDirectory)
struct PullRequestProvenanceEdgeTests {
    private let fixture = ProvenanceFixture()
    private let link = "https://github.com/o/r/pull/42"

    private func created(_ command: String, answer: String) -> PullRequestProvenance {
        fixture.build([
            fixture.toolUse(1, id: "a", command: command, at: fixture.at(1)),
            fixture.toolResult(2, id: "a", text: answer, at: fixture.at(1)),
        ])
    }

    @Test("a create counts only when the first link it printed is this pull request's", arguments: [
        ("gh pr create -R other/repo --fill", "https://github.com/other/repo/pull/42"),
        ("gh pr create --fill && gh pr list", "https://github.com/o/r/pull/7\nhttps://github.com/o/r/pull/42"),
        ("gh pr create --body 'see https://github.com/o/r/pull/42'", "https://github.com/o/r/pull/43"),
    ])
    func firstLinkMustBeThisOne(_ command: String, _ answer: String) {
        #expect(created(command, answer: answer).opener == .notSeenInAnyChat)
    }

    @Test("the link is compared without case or a trailing slash")
    func linkNormalised() {
        #expect(created("gh pr create --fill", answer: "HTTPS://github.com/O/R/pull/42/\n").opener != .notSeenInAnyChat)
    }

    @Test("an MCP create that answers with a number and no link names nobody")
    func mcpWithoutLink() {
        let rows = [
            fixture.toolUse(1, id: "m", name: "mcp__github__create_pull_request", command: "", at: fixture.at(1)),
            fixture.toolResult(2, id: "m", text: "{\"number\": 42}", at: fixture.at(1)),
        ]
        #expect(fixture.build(rows).opener == .notSeenInAnyChat)
    }

    @Test("an MCP create whose first link is another pull request names nobody")
    func mcpWithAnotherLink() {
        let rows = [
            fixture.toolUse(1, id: "m", name: "mcp__github__create_pull_request", command: "", at: fixture.at(1)),
            fixture.toolResult(
                2, id: "m", text: "{\"html_url\": \"https://github.com/o/r/pull/41\", \"body\": \"\(link)\"}",
                at: fixture.at(1)
            ),
        ]
        #expect(fixture.build(rows).opener == .notSeenInAnyChat)
    }

    @Test("commands that only mention create, or create behind an or, open nothing", arguments: [
        "gh pr comment 42 --body create",
        "gh pr view --json url || gh pr create --fill",
        "gh pr create -h",
    ])
    func notCreates(_ command: String) {
        #expect(!PullRequestCreation.isCreation(command))
    }

    @Test("a create inside a heredoc body is still the create")
    func heredocBodyCreate() {
        let command = "gh pr create --title x --body \"$(cat <<'EOF'\nsee \"quoted\" text\nEOF\n)\""
        #expect(PullRequestCreation.isCreation(command))
    }

    @Test("a call asked to run in the background is never read, whatever its result says")
    func askedForTheBackground() {
        let rows = [
            fixture.toolUse(1, id: "a", command: "swift test", at: fixture.at(1), background: true),
            fixture.toolResult(2, id: "a", text: "Started b7 in the background", at: fixture.at(2)),
        ]
        #expect(fixture.build(rows).tests.first?.outcome == .unclear(.inBackground))
    }

    @Test("after two changes of agent a call belongs to the latest one before it")
    func twoHandoffsBefore() throws {
        let rows = [
            fixture.handoff(2, to: .codex, model: "gpt-5.5", from: .claudeCode),
            fixture.handoff(5, to: .grok, model: "grok-5", from: .codex),
            fixture.toolUse(8, id: "c", command: "gh pr create --fill", at: fixture.at(1)),
            fixture.toolResult(9, id: "c", text: link, at: fixture.at(1)),
        ]
        let opener = try #require(fixture.author(fixture.build(rows)))
        #expect(opener.agentKind == .grok)
        #expect(opener.model == "grok-5")
    }

    @Test("the last commit is the later of the local head and the pull request's head")
    func lastCommitIsTheLater() async throws {
        let root = TestScratch.unique("provenance-commits")
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        let environment = [
            "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.com",
            "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.com",
        ]
        _ = try await Shell.run("git", ["init", "-q"], cwd: root)
        for (index, stamp) in ["1800000000", "1800000600"].enumerated() {
            var dated = environment
            dated["GIT_AUTHOR_DATE"] = "\(stamp) +0000"
            dated["GIT_COMMITTER_DATE"] = "\(stamp) +0000"
            _ = try await Shell.run(
                "git", ["commit", "-q", "--allow-empty", "-m", "c\(index)"], cwd: root, env: dated
            )
        }
        let newer = try await Git.headSHA(of: root)
        _ = try await Shell.run("git", ["checkout", "-q", "HEAD~1"], cwd: root)
        let older = try await Git.headSHA(of: root)
        _ = try await Shell.run("git", ["checkout", "-q", newer], cwd: root)
        #expect(await Git.lastCommitDate(of: root, pullRequestHead: older) == Date(timeIntervalSince1970: 1_800_000_600))
        _ = try await Shell.run("git", ["checkout", "-q", older], cwd: root)

        let later = await Git.lastCommitDate(of: root, pullRequestHead: newer)
        #expect(later == Date(timeIntervalSince1970: 1_800_000_600))
        let local = await Git.lastCommitDate(of: root, pullRequestHead: nil)
        #expect(local == Date(timeIntervalSince1970: 1_800_000_000))
        let unfetched = await Git.lastCommitDate(of: root, pullRequestHead: String(repeating: "a", count: 40))
        #expect(unfetched == nil)
    }

    @Test("a Bitbucket link names its pull request")
    func bitbucketLink() {
        #expect(PullRequestCreation.firstLink(in: "Created https://bitbucket.org/o/r/pull-requests/9 ok")
            == "https://bitbucket.org/o/r/pull-requests/9")
    }

    @Test("a create that only previews names nobody", arguments: ["gh pr create -w", "gh pr create --dry-run"])
    func previews(_ command: String) {
        #expect(!PullRequestCreation.isCreation(command))
    }

    @Test("either way of saying a command timed out is cut short", arguments: [
        "Command timed out", "Error: the command timed out after 120s",
    ])
    func timeouts(_ text: String) {
        let rows = [
            fixture.toolUse(1, id: "a", command: "swift test", at: fixture.at(1)),
            fixture.toolResult(2, id: "a", text: text, isError: true, at: fixture.at(2)),
        ]
        #expect(fixture.build(rows).tests.first?.outcome == .unclear(.cutShort))
    }

    @Test("a clean exit that said no tests ran is not a pass", arguments: [
        "testing: warning: no tests to run\nPASS", "running 0 tests", "Test run with 0 tests passed",
    ])
    func noTestsRan(_ text: String) {
        let rows = [
            fixture.toolUse(1, id: "a", command: "go test -run Typo ./...", at: fixture.at(1)),
            fixture.toolResult(2, id: "a", text: text, at: fixture.at(2)),
        ]
        #expect(fixture.build(rows).tests.first?.outcome == .unclear(.noTestsRan))
    }

    @Test("a tool use read twice is still one run")
    func replayedUse() {
        let use = fixture.toolUse(1, id: "a", command: "swift test", at: fixture.at(1))
        let rows = [use, use, fixture.toolResult(2, id: "a", at: fixture.at(2))]
        #expect(fixture.build(rows).tests.first?.runCount == 1)
    }

    @Test("output that counted tests is a pass, even beside a section that ran none", arguments: [
        "10 passing (2s)",
        "running 12 tests\ntest result: ok\n   Doc-tests core\nrunning 0 tests\ntest result: ok",
        "Executed 0 tests, with 0 failures\nTest run with 140 tests in 9 suites passed",
        "===== 5 passed in 0.1s =====",
    ])
    func countedTests(_ text: String) {
        let rows = [
            fixture.toolUse(1, id: "a", command: "swift test", at: fixture.at(1)),
            fixture.toolResult(2, id: "a", text: text, at: fixture.at(2)),
        ]
        #expect(fixture.build(rows).tests.first?.outcome == .passed)
    }

    @Test("output that ran nothing in the words of PHPUnit or Jest is not a pass", arguments: [
        "No tests executed!", "Tests:       42 skipped, 42 total",
    ])
    func otherRunnersRanNothing(_ text: String) {
        let rows = [
            fixture.toolUse(1, id: "a", command: "vendor/bin/phpunit --filter Typo", at: fixture.at(1)),
            fixture.toolResult(2, id: "a", text: text, at: fixture.at(2)),
        ]
        #expect(fixture.build(rows).tests.first?.outcome == .unclear(.noTestsRan))
    }

    @Test("with two tests in one line, one that ran nothing is not hidden by the other's count")
    func twoTestsOneEmpty() {
        let rows = [
            fixture.toolUse(1, id: "a", command: "swift test --filter Typo && npm test", at: fixture.at(1)),
            fixture.toolResult(2, id: "a", text: "No matching test cases were run\n10 passing", at: fixture.at(2)),
        ]
        #expect(fixture.build(rows).tests.first?.outcome == .unclear(.noTestsRan))
    }

    @Test("changes of agent and results are kept rows too, and a result does not move the read position")
    func keptRows() {
        var ledger = TranscriptToolLedger()
        var mark = fixture.handoff(2, to: .codex, model: "gpt-5.5", from: .claudeCode)
        mark.id = 7
        var result = fixture.toolResult(4, id: "a", at: fixture.at(1))
        result.id = 9
        var use = fixture.toolUse(3, id: "a", command: "swift test", at: fixture.at(1))
        use.id = 8
        ledger.ingest([mark, use])
        ledger.ingest([result])
        #expect(ledger.keptMessageIDs == [7, 8, 9])
        #expect(ledger.lastMessageID == 8)
    }
}
