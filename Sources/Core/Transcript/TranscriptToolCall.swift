import Foundation

public struct TranscriptToolCall: Sendable, Equatable {
    public struct Result: Sendable, Equatable {
        public let isError: Bool
        public let isRefused: Bool
        public let text: String
    }

    public let sessionID: SessionID
    public let seq: Int
    public let name: String
    public let command: String?
    public let startedAt: Date
    public let isInBackground: Bool
    public let result: Result?

    public static let shellToolNames: Set<String> = ["Bash", "Shell"]

    public var isShell: Bool { Self.shellToolNames.contains(name) && command != nil }

    public static func read(_ rows: [Message]) -> [TranscriptToolCall] {
        var results: [String: Result] = [:]
        var uses: [(row: Message, use: AgentToolUse)] = []
        for row in rows {
            switch ConversationHandoff.event(row) {
            case .toolResult(let result)? where row.kind == .toolResult:
                results["\(row.sessionID.rawValue)|\(result.toolUseID)"] = Result(
                    isError: result.isError, isRefused: result.refusal != nil, text: result.text
                )
            case .toolUse(let use)? where row.kind == .toolUse:
                uses.append((row, use))
            default:
                continue
            }
        }
        return uses.map { row, use in
            TranscriptToolCall(
                sessionID: row.sessionID,
                seq: row.seq,
                name: use.name,
                command: use.input["command"]?.stringValue,
                startedAt: row.createdAt,
                isInBackground: use.input["run_in_background"]?.boolValue == true,
                result: results["\(row.sessionID.rawValue)|\(use.id)"]
            )
        }
    }
}
