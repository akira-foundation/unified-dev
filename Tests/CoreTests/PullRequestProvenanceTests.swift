import Foundation
import Testing
@testable import Core

@Suite("PullRequestProvenance")
struct PullRequestProvenanceTests {
    private let chat = SessionID("chat-1")
    private let commit = Date(timeIntervalSince1970: 1_800_000_000)

    private func at(_ minutes: Double) -> Date { commit.addingTimeInterval(minutes * 60) }

    private func toolUse(
        _ seq: Int, id: String, name: String = "Bash", command: String, at date: Date, background: Bool = false,
        session: SessionID? = nil, model: String? = nil
    ) -> Message {
        var input: [String: JSONValue] = ["command": .string(command)]
        if background { input["run_in_background"] = .bool(true) }
        var message: [String: JSONValue] = [
            "content": .array([.object([
                "type": .string("tool_use"), "id": .string(id), "name": .string(name), "input": .object(input),
            ])]),
        ]
        if let model { message["model"] = .string(model) }
        let json: JSONValue = .object(["type": .string("assistant"), "message": .object(message)])
        return Message(
            sessionID: session ?? chat, seq: seq, kind: .toolUse, payload: Data(json.compactJSON.utf8),
            createdAt: date, refID: id
        )
    }

    private func toolResult(
        _ seq: Int, id: String, text: String = "", isError: Bool = false, at date: Date, session: SessionID? = nil,
        refusal: String? = nil
    ) -> Message {
        var members: [String: JSONValue] = [
            "type": .string("user"),
            "message": .object([
                "content": .array([.object([
                    "type": .string("tool_result"), "tool_use_id": .string(id), "content": .string(text),
                    "is_error": .bool(isError),
                ])]),
            ]),
        ]
        if let refusal {
            members["tool_result_meta"] = .array([.object([
                "id": .string(id), "non_execution_kind": .string(refusal),
            ])])
        }
        return Message(
            sessionID: session ?? chat, seq: seq, kind: .toolResult,
            payload: Data(JSONValue.object(members).compactJSON.utf8), createdAt: date, refID: id
        )
    }

    private func handoff(_ seq: Int, to agent: AgentKind, model: String, from: AgentKind) -> Message {
        Message(
            sessionID: chat, seq: seq, kind: .handoff,
            payload: HandoffMark.continued(agent: agent, model: model, from: from).payload, createdAt: at(0)
        )
    }

    private func build(_ rows: [Message], number: Int = 42, lastCommitAt: Date?? = nil) -> PullRequestProvenance {
        let session = Session(
            id: chat, workspaceID: WorkspaceID("ws"), title: "Provenance", model: "claude-opus-5-5",
            agentKind: .claudeCode
        )
        var ledger = TranscriptToolLedger()
        ledger.ingest(rows)
        return PullRequestProvenance.build(
            pullRequestNumber: number, workspaceName: "feature",
            chats: [PullRequestProvenance.Chat(session: session, handoffs: ledger.handoffs(in: chat))],
            calls: ledger.recorded, lastCommitAt: lastCommitAt ?? commit
        )
    }

    private func author(_ provenance: PullRequestProvenance) -> PullRequestProvenance.Author? {
        guard case .agent(let author) = provenance.opener else { return nil }
        return author
    }

    @Test("the chat whose create named this pull request opened it, under the agent of that moment")
    func openerIsTheChatThatRanCreate() throws {
        let rows = [
            handoff(8, to: .codex, model: "gpt-5.5", from: .claudeCode),
            toolUse(10, id: "c", command: "gh pr create --base develop --title \"feat: x\"", at: at(5)),
            toolResult(11, id: "c", text: "https://github.com/o/r/pull/42", at: at(5.1)),
            handoff(20, to: .grok, model: "grok-5", from: .codex),
        ]
        let opener = try #require(author(build(rows)))
        #expect(opener.agentKind == .codex)
        #expect(opener.model == "gpt-5.5")
        #expect(opener.chatTitle == "Provenance")
        #expect(opener.workspaceName == "feature")
        #expect(opener.at == at(5))
    }

    @Test("a chat that never changed agent names its own agent and model")
    func openerFallsBackToTheChat() throws {
        let rows = [
            toolUse(1, id: "c", command: "gh pr create --fill", at: at(1)),
            toolResult(2, id: "c", text: "https://github.com/o/r/pull/42", at: at(1)),
        ]
        let opener = try #require(author(build(rows)))
        #expect(opener.agentKind == .claudeCode)
        #expect(opener.model == "claude-opus-5-5")
    }

    @Test("a create that named another pull request, failed or was never answered opens nothing")
    func otherCreatesDoNotCount() {
        let rows = [
            toolUse(1, id: "a", command: "gh pr create", at: at(1)),
            toolResult(2, id: "a", text: "https://github.com/o/r/pull/7", at: at(1)),
            toolUse(3, id: "b", command: "gh pr create", at: at(2)),
            toolResult(4, id: "b", text: "a pull request already exists", isError: true, at: at(2)),
            toolUse(5, id: "c", command: "gh pr create", at: at(3)),
        ]
        #expect(build(rows).opener == .notSeenInAnyChat)
    }

    @Test("with no create in any chat nothing is attributed")
    func noCreateMeansByHand() {
        let rows = [toolUse(1, id: "a", command: "swift test", at: at(1)), toolResult(2, id: "a", at: at(2))]
        #expect(build(rows).opener == .notSeenInAnyChat)
    }

    @Test("a test that exited cleanly after the last commit is passed and current")
    func passedAndCurrent() throws {
        let rows = [
            toolUse(1, id: "a", command: "./Tools/test-core.sh Store", at: at(3)),
            toolResult(2, id: "a", text: "Test run with 12 tests passed", at: at(4)),
        ]
        let run = try #require(build(rows).tests.first)
        #expect(run.outcome == .passed)
        #expect(run.freshness == .afterLastCommit)
        #expect(run.author.at == at(3))
    }

    @Test("a test run before the last commit is stale even when it passed")
    func staleBeforeCommit() throws {
        let rows = [toolUse(1, id: "a", command: "make test", at: at(-10)), toolResult(2, id: "a", at: at(-9))]
        let run = try #require(build(rows).tests.first)
        #expect(run.outcome == .passed)
        #expect(run.freshness == .beforeLastCommit)
    }

    @Test("without a commit date the freshness is unknown rather than current")
    func noCommitDate() {
        let rows = [toolUse(1, id: "a", command: "make test", at: at(1)), toolResult(2, id: "a", at: at(2))]
        #expect(build(rows, lastCommitAt: .some(nil)).tests.first?.freshness == .lastCommitUnknown)
    }

    @Test("an error result of a bare run is a failure")
    func failed() {
        let rows = [
            toolUse(1, id: "a", command: "swift test", at: at(1)),
            toolResult(2, id: "a", text: "error: 2 tests failed", isError: true, at: at(2)),
        ]
        #expect(build(rows).tests.first?.outcome == .failed)
    }

    @Test("a clean exit behind a pipe is never shown as passed")
    func pipeIsNotGreen() {
        let rows = [
            toolUse(1, id: "a", command: "swift test 2>&1 | tail -20", at: at(1)),
            toolResult(2, id: "a", text: "Test run with 3 tests passed", at: at(2)),
        ]
        #expect(build(rows).tests.first?.outcome == .unclear(.exitHidden))
    }

    @Test("a failure after a build in the same command may not be the tests'")
    func failureBeforeTests() {
        let rows = [
            toolUse(1, id: "a", command: "swift build && swift test", at: at(1)),
            toolResult(2, id: "a", text: "error: compile", isError: true, at: at(2)),
        ]
        #expect(build(rows).tests.first?.outcome == .unclear(.failedPerhapsBeforeTheTests))
    }

    @Test("no result and a background run are never green")
    func unseenResults() {
        let rows = [
            toolUse(1, id: "a", command: "swift test", at: at(1)),
            toolUse(2, id: "b", command: "make test", at: at(2), background: true),
            toolResult(3, id: "b", text: "Command running in background", at: at(2)),
        ]
        let outcomes = Dictionary(uniqueKeysWithValues: build(rows).tests.map { ($0.command, $0.outcome) })
        #expect(outcomes["swift test"] == .unclear(.noResult))
        #expect(outcomes["make test"] == .unclear(.inBackground))
    }

    @Test("a refused tool call is shown as not run rather than failed")
    func refused() {
        let rows = [
            toolUse(1, id: "a", command: "swift test", at: at(1)),
            toolResult(2, id: "a", text: "denied", isError: true, at: at(1), refusal: "user-rejected"),
        ]
        #expect(build(rows).tests.first?.outcome == .unclear(.refused))
    }

    @Test("repeated runs of one command show the latest, newest first, and count them")
    func latestPerCommand() {
        let rows = [
            toolUse(1, id: "a", command: "swift test", at: at(-5)),
            toolResult(2, id: "a", isError: true, at: at(-4)),
            toolUse(3, id: "b", command: "make test", at: at(2)),
            toolResult(4, id: "b", at: at(3)),
            toolUse(5, id: "c", command: "swift test", at: at(6)),
            toolResult(6, id: "c", at: at(7)),
        ]
        let tests = build(rows).tests
        #expect(tests.map(\.command) == ["swift test", "make test"])
        #expect(tests.first?.outcome == .passed)
        #expect(tests.first?.runCount == 2)
    }

    @Test("a result is paired with its use within the same chat only")
    func resultsDoNotCrossChats() {
        let rows = [
            toolUse(1, id: "a", command: "swift test", at: at(1)),
            toolResult(1, id: "a", at: at(2), session: SessionID("chat-2")),
        ]
        #expect(build(rows).tests.first?.outcome == .unclear(.noResult))
    }

    @Test("rows of a chat outside the workspace are left out")
    func foreignChatsIgnored() {
        let rows = [toolUse(1, id: "a", command: "swift test", at: at(1), session: SessionID("elsewhere"))]
        #expect(build(rows).tests.isEmpty)
    }

    @Test("a Codex shell call counts like a Claude Code one")
    func codexShell() {
        let rows = [
            toolUse(1, id: "a", name: "Shell", command: "/bin/zsh -lc 'cargo test'", at: at(1)),
            toolResult(2, id: "a", text: "Exited 101", isError: true, at: at(2)),
        ]
        #expect(build(rows).tests.first?.outcome == .failed)
    }

    @Test("a tool that is not a shell is not a test run, whatever its input says")
    func nonShellIgnored() {
        let rows = [toolUse(1, id: "a", name: "Task", command: "swift test", at: at(1))]
        #expect(build(rows).tests.isEmpty)
    }

    @Test("the pull request number is read from GitHub and Bitbucket links")
    func numbers() {
        #expect(PullRequestCreation.numbers(in: "https://github.com/o/r/pull/42\n") == [42])
        #expect(PullRequestCreation.numbers(in: "https://bitbucket.org/o/r/pull-requests/9") == [9])
        #expect(PullRequestCreation.numbers(in: "created").isEmpty)
    }

    @Test("Bitbucket's create, a wrapped create and an MCP create count as opening a pull request")
    func otherCreators() {
        #expect(PullRequestCreation.isCreation("bkt pr create --title x"))
        #expect(PullRequestCreation.isCreation("bash -lc 'gh pr create --fill'"))
        #expect(!PullRequestCreation.isCreation("gh pr view 42"))
        #expect(PullRequestCreation.isCreation("gh --repo o/r pr create --fill"))
        #expect(PullRequestCreation.isCreation("/opt/homebrew/bin/gh pr create"))
        let rows = [
            toolUse(1, id: "m", name: "mcp__github__create_pull_request", command: "", at: at(1)),
            toolResult(2, id: "m", text: "{\"number\": 42, \"state\": \"open\"}", at: at(1)),
        ]
        #expect(author(build(rows)) != nil)
    }

    @Test("the commit time git prints is read as seconds since the epoch")
    func commitTime() {
        #expect(Git.parseCommitTime("1800000000") == commit)
        #expect(Git.parseCommitTime("") == nil)
    }

    @Test("a create whose result names no pull request is not attributed")
    func createWithoutNumber() {
        let rows = [
            toolUse(1, id: "a", command: "gh pr create --fill", at: at(1)),
            toolResult(2, id: "a", text: "Creating pull request", at: at(1)),
        ]
        #expect(build(rows).opener == .notSeenInAnyChat)
    }

    @Test("a call before the first change of agent belongs to the agent that was left")
    func beforeTheFirstHandoff() throws {
        let rows = [
            toolUse(3, id: "c", command: "gh pr create", at: at(1)),
            toolResult(4, id: "c", text: "https://github.com/o/r/pull/42", at: at(1)),
            handoff(8, to: .codex, model: "gpt-5.5", from: .grok),
        ]
        let opener = try #require(author(build(rows)))
        #expect(opener.agentKind == .grok)
        #expect(opener.model == "")
    }

    @Test("a chat that went back to an agent names the agent of the latest change before the call")
    func reEnteredAgent() throws {
        let rows = [
            handoff(10, to: .codex, model: "gpt-5.5", from: .claudeCode),
            toolUse(12, id: "c", command: "gh pr create", at: at(1)),
            toolResult(13, id: "c", text: "https://github.com/o/r/pull/42", at: at(1)),
            handoff(20, to: .claudeCode, model: "claude-opus-5-5", from: .codex),
            handoff(30, to: .grok, model: "grok-5", from: .claudeCode),
        ]
        #expect(try #require(author(build(rows))).agentKind == .codex)
    }

    @Test("the model written on the tool call itself wins over the one the chat switched to")
    func modelFromTheCall() throws {
        let rows = [
            handoff(2, to: .codex, model: "gpt-5.5", from: .claudeCode),
            toolUse(4, id: "c", command: "gh pr create", at: at(1), model: "gpt-5.5-mini"),
            toolResult(5, id: "c", text: "https://github.com/o/r/pull/42", at: at(1)),
        ]
        #expect(try #require(author(build(rows))).model == "gpt-5.5-mini")
    }

    @Test("of two creates naming the pull request, the later one opened it")
    func latestCreateWins() throws {
        let rows = [
            toolUse(2, id: "a", command: "gh pr create", at: at(1)),
            toolResult(3, id: "a", text: "https://github.com/o/r/pull/42", at: at(1)),
            handoff(10, to: .grok, model: "grok-5", from: .claudeCode),
            toolUse(12, id: "b", command: "gh pr create", at: at(4)),
            toolResult(13, id: "b", text: "https://github.com/o/r/pull/42", at: at(4)),
        ]
        let opener = try #require(author(build(rows)))
        #expect(opener.agentKind == .grok)
        #expect(opener.at == at(4))
    }

    @Test("a run that started in the second of the last commit counts as after it")
    func freshnessBoundary() {
        let rows = [toolUse(1, id: "a", command: "make test", at: commit), toolResult(2, id: "a", at: at(1))]
        #expect(build(rows).tests.first?.freshness == .afterLastCommit)
    }

    @Test("a create that only looked or whose exit another command decides opens nothing", arguments: [
        "gh pr create --fill || gh pr view --json url",
        "gh pr create --fill 2>&1 | tail -3",
        "gh pr create --help",
        "gh pr create --web",
    ])
    func createThatDidNotOpen(_ command: String) {
        let rows = [
            toolUse(1, id: "a", command: command, at: at(1)),
            toolResult(2, id: "a", text: "https://github.com/o/r/pull/42", at: at(1)),
        ]
        #expect(build(rows).opener == .notSeenInAnyChat)
    }

    @Test("a run moved to the background or cut short is never green")
    func cutShortRuns() {
        let rows = [
            toolUse(1, id: "a", command: "swift test", at: at(1)),
            toolResult(2, id: "a", text: "Command running in background with ID: b1", at: at(2)),
            toolUse(3, id: "b", command: "make test", at: at(3)),
            toolResult(4, id: "b", text: "Command timed out after 2m 0.0s", isError: true, at: at(4)),
            toolUse(5, id: "c", command: "cargo test", at: at(5)),
            toolResult(6, id: "c", text: "[Request interrupted by user for tool use]", isError: true, at: at(6)),
        ]
        let outcomes = Dictionary(uniqueKeysWithValues: build(rows).tests.map { ($0.command, $0.outcome) })
        #expect(outcomes["swift test"] == .unclear(.inBackground))
        #expect(outcomes["make test"] == .unclear(.cutShort))
        #expect(outcomes["cargo test"] == .unclear(.cutShort))
    }

    @Test("the ledger reads in batches and pairs a result with a use read earlier")
    func ledgerReadsInBatches() {
        var ledger = TranscriptToolLedger()
        var use = toolUse(1, id: "a", command: "swift test", at: at(1))
        use.id = 10
        var result = toolResult(2, id: "a", at: at(2))
        result.id = 11
        var unrelated = toolUse(3, id: "z", command: "ls", at: at(3))
        unrelated.id = 12
        ledger.ingest([use])
        ledger.ingest([result, unrelated])
        #expect(ledger.lastMessageID == 12)
        #expect(ledger.recorded.count == 1)
        #expect(ledger.recorded.first?.result?.isError == false)
    }
}
