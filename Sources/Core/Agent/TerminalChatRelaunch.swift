import Foundation

public enum TerminalChatRelaunch {
    public static func due(
        _ refused: [SessionID: AgentAccountRefusal],
        under resolution: AgentAccountResolution
    ) -> [SessionID] {
        refused
            .filter { !resolution.launch(for: $0.value.provider).isRefused }
            .map(\.key)
            .sorted { $0.rawValue < $1.rawValue }
    }
}
