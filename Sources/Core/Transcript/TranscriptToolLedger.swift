import Foundation

public struct TranscriptToolLedger: Sendable, Equatable {
    public struct Handoff: Sendable, Equatable {
        public let seq: Int
        public let agent: AgentKind
        public let model: String
        public let from: AgentKind
    }

    public private(set) var lastMessageID: Int64 = 0
    public private(set) var keptMessageIDs: Set<Int64> = []
    private var keys: [String] = []
    private var calls: [String: TranscriptToolCall] = [:]
    private var handoffs: [SessionID: [Handoff]] = [:]

    public init() {}

    public var recorded: [TranscriptToolCall] { keys.compactMap { calls[$0] } }

    public var awaitingResults: [SessionID: [String]] {
        keys.reduce(into: [:]) { found, key in
            guard let call = calls[key], call.result == nil, let id = key.split(separator: "|", maxSplits: 1).last
            else { return }
            found[call.sessionID, default: []].append(String(id))
        }
    }

    public func handoffs(in session: SessionID) -> [Handoff] {
        (handoffs[session] ?? []).sorted { $0.seq < $1.seq }
    }

    public mutating func ingest(_ rows: [Message]) {
        for row in rows {
            if row.kind != .toolResult { lastMessageID = max(lastMessageID, row.id) }
            if row.kind == .handoff, case .continued(let agent, let model, let from, _)? = HandoffMark.decode(row.payload) {
                handoffs[row.sessionID, default: []].append(Handoff(seq: row.seq, agent: agent, model: model, from: from))
                keptMessageIDs.insert(row.id)
            }
            switch TranscriptToolEvent.read(row) {
            case .use(let use)?: record(use, in: row)
            case .result(let result)?: settle(result, in: row)
            case nil: continue
            }
        }
    }

    private static func key(_ session: SessionID, _ toolUseID: String) -> String {
        "\(session.rawValue)|\(toolUseID)"
    }

    private static func model(of row: Message) -> String? {
        guard let model = JSONValue.parse(row.payload)?["message"]?["model"]?.stringValue, !model.isEmpty else {
            return nil
        }
        return model
    }

    private mutating func record(_ use: AgentToolUse, in row: Message) {
        let command = use.input["command"]?.stringValue
        let call = TranscriptToolCall(
            sessionID: row.sessionID, seq: row.seq, name: use.name, command: command, model: Self.model(of: row),
            startedAt: row.createdAt, isInBackground: use.input["run_in_background"]?.boolValue == true, result: nil
        )
        let shellCommand = call.isShell ? command : nil
        let matters = shellCommand.flatMap(TestCommand.recognise) != nil
            || PullRequestCreation.isCreation(toolName: use.name, command: shellCommand)
        let key = Self.key(row.sessionID, use.id)
        guard matters, calls[key] == nil else { return }
        keys.append(key)
        calls[key] = call
        keptMessageIDs.insert(row.id)
    }

    private mutating func settle(_ result: AgentToolResult, in row: Message) {
        let key = Self.key(row.sessionID, result.toolUseID)
        guard calls[key] != nil else { return }
        calls[key]?.result = TranscriptToolCall.reading(result)
        keptMessageIDs.insert(row.id)
    }
}
