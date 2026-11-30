import Foundation

public struct TranscriptToolCall: Sendable, Equatable {
    public struct Result: Sendable, Equatable {
        public let isError: Bool
        public let isRefused: Bool
        public let wentToBackground: Bool
        public let wasCutShort: Bool
        public let ranNoTests: Bool
        public let firstPullRequestLink: String?
    }

    public let sessionID: SessionID
    public let seq: Int
    public let name: String
    public let command: String?
    public let model: String?
    public let startedAt: Date
    public let isInBackground: Bool
    public internal(set) var result: Result?

    public var isShell: Bool { OrchestratorToolGuard.shellTools.contains(name) && command != nil }

    static func reading(_ result: AgentToolResult) -> Result {
        let text = result.text
        return Result(
            isError: result.isError,
            isRefused: result.refusal != nil,
            wentToBackground: text.hasPrefix("Command running in background"),
            wasCutShort: cutShortMarks.contains { text.contains($0) },
            ranNoTests: noTestsMarks.contains { text.lowercased().contains($0) },
            firstPullRequestLink: PullRequestCreation.firstLink(in: text)
        )
    }

    private static let cutShortMarks = ["Request interrupted by user", "Command timed out", "timed out after"]
    private static let noTestsMarks = [
        "no tests to run", "running 0 tests", "no matching test cases were run", "executed 0 tests",
        "no tests found", "no tests ran", "collected 0 items", "no test files found", "test run with 0 tests",
        "0 passing",
    ]
}
