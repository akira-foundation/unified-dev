import Foundation
import Testing
@testable import Core

@Suite("What a tally of commands says about each one", .tags(.git, .subprocess), .scratchDirectory)
struct SpawnTallyTests {
    @Test("a command is named with the status it ended with")
    func namesTheStatus() async throws {
        let tally = SpawnTally()
        _ = try await Shell.$spawnTally.withValue(tally) { try await Shell.run("sh", ["-c", "exit 3"]) }

        #expect(tally.count == 1)
        #expect(tally.description.hasPrefix("sh -c exit 3 -> exit 3 after "))
    }

    @Test("a command that ran out of time says so")
    func namesTheTimeout() async throws {
        let tally = SpawnTally()
        await #expect(throws: ShellFailure.self) {
            try await Shell.$spawnTally.withValue(tally) {
                try await Shell.run("sh", ["-c", "sleep 45"], timeout: .milliseconds(50))
            }
        }

        #expect(tally.count == 1)
        #expect(tally.description.contains("timed out."))
    }

    @Test("a snapshot that cannot compare the worktree is captured in full, and the tally names the command that failed")
    func namesWhyASnapshotWasNotReused() async throws {
        let fixture = try await TurnSnapshotReuseFixture("tally-fallback")
        defer { fixture.repo.cleanUp() }
        _ = try await fixture.completedTurn(1)
        let git = try #require(Shell.which("git"))
        let failing = TestScratch.unique("git")
        let script = "#!/bin/sh\ncase \"$*\" in *--modified*) exit 9;; esac\nexec '\(git)' \"$@\"\n"
        try Data(script.utf8).write(to: URL(fileURLWithPath: failing))
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: failing)
        let tally = SpawnTally()

        let next = try await Shell.$executableLookup.withValue({ $0 == "git" ? failing : nil }) {
            try await fixture.begin(3, counting: tally)
        }

        #expect(try await fixture.files(next.before.worktreeRef).contains("agent.txt"))
        #expect(tally.count > 5, "\(tally)")
        #expect(tally.description.split(separator: "\n").contains { $0.contains("--modified") && $0.contains("-> exit 9 after ") })
    }
}
