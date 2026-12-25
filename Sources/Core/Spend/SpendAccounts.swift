import Foundation

public enum SpendAccounts {
    public static let unknown = "Unknown account"

    public static func defaultHomes(home: URL = TranscriptHome.resolve()) -> [AgentAccountHome] {
        [AgentKind.claudeCode, .codex].compactMap { AgentAccountHome.defaultHome(for: $0, home: home) }
    }
}
