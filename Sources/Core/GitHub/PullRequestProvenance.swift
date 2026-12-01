import Foundation

public struct PullRequestProvenance: Sendable, Equatable {
    public struct Chat: Sendable, Equatable {
        public let session: Session
        public let handoffs: [TranscriptToolLedger.Handoff]

        public init(session: Session, handoffs: [TranscriptToolLedger.Handoff]) {
            self.session = session
            self.handoffs = handoffs
        }

        func agent(of call: TranscriptToolCall) -> (kind: AgentKind, model: String) {
            let switched = handoffs.last { $0.seq <= call.seq }
            let kind = switched?.agent ?? handoffs.first?.from ?? session.agentKind
            let known = switched?.model ?? (handoffs.isEmpty ? session.model : "")
            return (kind, call.model ?? known)
        }
    }

    public struct Author: Sendable, Equatable {
        public let agentKind: AgentKind
        public let model: String
        public let chatTitle: String
        public let workspaceName: String
        public let at: Date

        public init(agentKind: AgentKind, model: String, chatTitle: String, workspaceName: String, at: Date) {
            self.agentKind = agentKind
            self.model = model
            self.chatTitle = chatTitle
            self.workspaceName = workspaceName
            self.at = at
        }
    }

    public enum Opener: Sendable, Equatable {
        case agent(Author)
        case notSeenInAnyChat
    }

    public enum Outcome: Sendable, Equatable {
        case passed
        case failed
        case unclear(Unclear)
    }

    public enum Unclear: Sendable, Equatable {
        case noResult
        case inBackground
        case cutShort
        case refused
        case exitHidden
        case noTestsRan
        case failedPerhapsBeforeTheTests
    }

    public enum Freshness: Sendable, Equatable {
        case afterLastCommit
        case beforeLastCommit
        case lastCommitUnknown
    }

    public struct TestRun: Sendable, Equatable, Identifiable {
        public let command: String
        public let author: Author
        public let outcome: Outcome
        public let freshness: Freshness
        public let runCount: Int

        public var id: String { command }

        public init(command: String, author: Author, outcome: Outcome, freshness: Freshness, runCount: Int) {
            self.command = command
            self.author = author
            self.outcome = outcome
            self.freshness = freshness
            self.runCount = runCount
        }
    }

    public let opener: Opener
    public let tests: [TestRun]
    public let lastCommitAt: Date?

    public init(opener: Opener, tests: [TestRun], lastCommitAt: Date?) {
        self.opener = opener
        self.tests = tests
        self.lastCommitAt = lastCommitAt
    }

    public static func build(
        pullRequestURL: String,
        workspaceName: String,
        chats: [Chat],
        calls recorded: [TranscriptToolCall],
        lastCommitAt: Date?
    ) -> PullRequestProvenance {
        let byID = Dictionary(chats.map { ($0.session.id, $0) }, uniquingKeysWith: { first, _ in first })
        let calls = recorded.filter { byID[$0.sessionID] != nil }
        let author: (TranscriptToolCall) -> Author? = { call in
            guard let chat = byID[call.sessionID] else { return nil }
            let agent = chat.agent(of: call)
            return Author(
                agentKind: agent.kind, model: agent.model,
                chatTitle: chat.session.title, workspaceName: workspaceName, at: call.startedAt
            )
        }
        let opening = calls
            .filter { PullRequestCreation.opened(pullRequestURL, by: $0) }
            .max { $0.startedAt < $1.startedAt }
        return PullRequestProvenance(
            opener: opening.flatMap(author).map(Opener.agent) ?? .notSeenInAnyChat,
            tests: testRuns(calls, author: author, lastCommitAt: lastCommitAt),
            lastCommitAt: lastCommitAt
        )
    }

    static func testRuns(
        _ calls: [TranscriptToolCall], author: (TranscriptToolCall) -> Author?, lastCommitAt: Date?
    ) -> [TestRun] {
        let recognised = calls.compactMap { call -> (TranscriptToolCall, TestCommand)? in
            guard call.isShell, let command = call.command, let test = TestCommand.recognise(command) else { return nil }
            return (call, test)
        }
        let grouped = Dictionary(grouping: recognised) { $0.1.command }
        return grouped.values.compactMap { runs -> TestRun? in
            guard let (call, test) = runs.max(by: { $0.0.startedAt < $1.0.startedAt }),
                  let who = author(call) else { return nil }
            return TestRun(
                command: test.command,
                author: who,
                outcome: outcome(of: call, test),
                freshness: freshness(call.startedAt, lastCommitAt: lastCommitAt),
                runCount: runs.count
            )
        }
        .sorted { $0.author.at > $1.author.at }
    }

    static func outcome(of call: TranscriptToolCall, _ test: TestCommand) -> Outcome {
        if call.isInBackground { return .unclear(.inBackground) }
        guard let result = call.result else { return .unclear(.noResult) }
        if result.isRefused { return .unclear(.refused) }
        if result.wentToBackground { return .unclear(.inBackground) }
        if result.wasCutShort { return .unclear(.cutShort) }
        if result.isError { return test.failureMeansFailed ? .failed : .unclear(.failedPerhapsBeforeTheTests) }
        if result.mentionsNoTests, result.countsTests == false || test.testCount > 1 {
            return .unclear(.noTestsRan)
        }
        return test.successMeansPassed ? .passed : .unclear(.exitHidden)
    }

    static func freshness(_ startedAt: Date, lastCommitAt: Date?) -> Freshness {
        guard let lastCommitAt else { return .lastCommitUnknown }
        return startedAt >= lastCommitAt ? .afterLastCommit : .beforeLastCommit
    }
}
