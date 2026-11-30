import Foundation

public struct TranscriptToolCall: Sendable, Equatable {
    public struct Result: Sendable, Equatable {
        public let isError: Bool
        public let isRefused: Bool
        public let wentToBackground: Bool
        public let wasCutShort: Bool
        public let mentionsNoTests: Bool
        public let countsTests: Bool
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
            mentionsNoTests: mentionsNoTests(text),
            countsTests: countsTests(text),
            firstPullRequestLink: PullRequestCreation.firstLink(in: text)
        )
    }

    private static let cutShortMarks = ["Request interrupted by user", "Command timed out", "timed out after"]

    static func mentionsNoTests(_ text: String) -> Bool {
        text.contains(/(?i)no tests to run|no matching test cases were run|no tests found|no tests ran/)
            || text.contains(/(?i)no test files found|(?:running|executed) 0 tests|collected 0 items/)
            || text.contains(/(?i)test run with 0 tests|(?:^|[^\d])0 passing|no tests executed/)
            || text.contains(/(?i)tests:\s+\d+ skipped, \d+ total/)
    }

    static func countsTests(_ text: String) -> Bool {
        text.contains(/(?i)(?:running|executed|with) [1-9]\d* tests?|collected [1-9]\d* items?/)
            || text.contains(/(?i)(?:^|[^\d])[1-9]\d* (?:passing|passed)/)
    }
}
