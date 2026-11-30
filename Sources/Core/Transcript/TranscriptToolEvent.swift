import Foundation

enum TranscriptToolEvent {
    case use(AgentToolUse)
    case result(AgentToolResult)

    static func read(_ row: Message) -> TranscriptToolEvent? {
        switch ConversationHandoff.event(row) {
        case .toolResult(let result)? where row.kind == .toolResult: .result(result)
        case .toolUse(let use)? where row.kind == .toolUse: .use(use)
        default: nil
        }
    }
}
