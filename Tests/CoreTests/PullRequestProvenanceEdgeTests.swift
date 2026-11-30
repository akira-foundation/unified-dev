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

    @Test("a run moved to the background in other words is still in the background")
    func otherBackgroundText() {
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

        let later = await Git.lastCommitDate(of: root, pullRequestHead: newer)
        #expect(later == Date(timeIntervalSince1970: 1_800_000_600))
        let local = await Git.lastCommitDate(of: root, pullRequestHead: nil)
        #expect(local == Date(timeIntervalSince1970: 1_800_000_000))
        let unfetched = await Git.lastCommitDate(of: root, pullRequestHead: String(repeating: "a", count: 40))
        #expect(unfetched == nil)
    }
}
