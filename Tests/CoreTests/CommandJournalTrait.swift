import Testing
@testable import Core

struct CommandJournalTrait: TestTrait, SuiteTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(
        for test: Test, testCase: Test.Case?, performing function: () async throws -> Void
    ) async throws {
        guard testCase != nil else { return try await function() }
        try await Shell.$spawnTally.withValue(SpawnTally()) { try await function() }
    }
}

extension Trait where Self == CommandJournalTrait {
    static var journalsCommands: Self { Self() }
}

extension Trait where Self == IssueHandlingTrait {
    static var namesCommandsInFailures: Self {
        .compactMapIssues { issue in
            guard let journal = Shell.spawnTally else { return issue }
            var named = issue
            named.comments.append("commands run outside a count of its own:\n\(journal)")
            return named
        }
    }
}
