import Foundation

public struct TerminalChatRefusal: Sendable, Equatable {
    public static let action = "Choose an account"
    public static let glyph = "person.crop.circle.badge.exclamationmark"

    public let title: String
    public let message: String

    public init(_ refusal: AgentAccountRefusal) {
        title = "\(refusal.provider.label) did not start"
        message = refusal.beforeStarting
    }
}

public enum TerminalChatPane: Sendable, Equatable {
    case setup
    case refused(TerminalChatRefusal)
    case terminal

    public static func decide(isPending: Bool, refusal: AgentAccountRefusal?) -> TerminalChatPane {
        if let refusal { return .refused(TerminalChatRefusal(refusal)) }
        return isPending ? .setup : .terminal
    }
}
