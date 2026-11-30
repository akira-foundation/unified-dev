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
        session: SessionID? = nil
    ) -> Message {
        var input: [String: JSONValue] = ["command": .string(command)]
        if background { input["run_in_background"] = .bool(true) }
        let json: JSONValue = .object([
            "type": .string("assistant"),
            "message": .object([
                "content": .array([.object([
                    "type": .string("tool_use"), "id": .string(id), "name": .string(name), "input": .object(input),
                ])]),
            ]),
        ])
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

    private func segment(_ id: String, kind: AgentKind, model: String, entered: Int) -> SessionSegment {
        SessionSegment(
            id: SessionSegmentID(id), sessionID: chat, agentKind: kind, accountID: nil, agentSessionID: nil,
            model: model, effort: "", cursorSeq: 0, enteredSeq: entered, isActive: false, sourceReceivedSeq: nil
        )
    }

    private func build(
        _ rows: [Message], number: Int = 42, segments: [SessionSegment] = [], lastCommitAt: Date?? = nil
    ) -> PullRequestProvenance {
        let session = Session(
            id: chat, workspaceID: WorkspaceID("ws"), title: "Provenance", model: "claude-opus-5-5",
            agentKind: .claudeCode
        )
        return PullRequestProvenance.build(
            pullRequestNumber: number, workspaceName: "feature",
            chats: [PullRequestProvenance.Chat(session: session, segments: segments)],
            toolRows: rows, lastCommitAt: lastCommitAt ?? commit
        )
    }

    private func author(_ provenance: PullRequestProvenance) -> PullRequestProvenance.Author? {
        guard case .agent(let author) = provenance.opener else { return nil }
        return author
    }

    @Test("the chat whose create named this pull request opened it, under the agent of that moment")
    func openerIsTheChatThatRanCreate() throws {
        let rows = [
            toolUse(10, id: "c", command: "gh pr create --base develop --title \"feat: x\"", at: at(5)),
            toolResult(11, id: "c", text: "https://github.com/o/r/pull/42", at: at(5.1)),
        ]
        let segments = [
            segment("s1", kind: .claudeCode, model: "claude-opus-5-5", entered: 0),
            segment("s2", kind: .codex, model: "gpt-5.5", entered: 8),
            segment("s3", kind: .grok, model: "grok-5", entered: 20),
        ]
        let opener = try #require(author(build(rows, segments: segments)))
        #expect(opener.agentKind == .codex)
        #expect(opener.model == "gpt-5.5")
        #expect(opener.chatTitle == "Provenance")
        #expect(opener.workspaceName == "feature")
        #expect(opener.at == at(5))
    }

    @Test("without segments the chat's own agent and model are named")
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
        let mcp = TranscriptToolCall(
            sessionID: chat, seq: 1, name: "mcp__github__create_pull_request", command: nil, startedAt: at(1),
            isInBackground: false, result: .init(isError: false, isRefused: false, text: "{\"number\":42}")
        )
        #expect(PullRequestCreation.opened(42, by: mcp))
    }

    @Test("the commit time git prints is read as seconds since the epoch")
    func commitTime() {
        #expect(Git.parseCommitTime("1800000000") == commit)
        #expect(Git.parseCommitTime("") == nil)
    }
}
