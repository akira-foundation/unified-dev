import Foundation
@testable import Core

struct ProvenanceFixture {
    let chat = SessionID("chat-1")
    let commit = Date(timeIntervalSince1970: 1_800_000_000)

    func at(_ minutes: Double) -> Date { commit.addingTimeInterval(minutes * 60) }

    func toolUse(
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

    func toolResult(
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

    func handoff(_ seq: Int, to agent: AgentKind, model: String, from: AgentKind) -> Message {
        Message(
            sessionID: chat, seq: seq, kind: .handoff,
            payload: HandoffMark.continued(agent: agent, model: model, from: from).payload, createdAt: at(0)
        )
    }

    func build(_ rows: [Message], lastCommitAt: Date?? = nil) -> PullRequestProvenance {
        let session = Session(
            id: chat, workspaceID: WorkspaceID("ws"), title: "Provenance", model: "claude-opus-5-5",
            agentKind: .claudeCode
        )
        var ledger = TranscriptToolLedger()
        ledger.ingest(rows)
        return PullRequestProvenance.build(
            pullRequestURL: "https://github.com/o/r/pull/42", workspaceName: "feature",
            chats: [PullRequestProvenance.Chat(session: session, handoffs: ledger.handoffs(in: chat))],
            calls: ledger.recorded, lastCommitAt: lastCommitAt ?? commit
        )
    }

    func author(_ provenance: PullRequestProvenance) -> PullRequestProvenance.Author? {
        guard case .agent(let author) = provenance.opener else { return nil }
        return author
    }
}
