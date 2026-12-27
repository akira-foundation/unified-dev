import Foundation
import Testing
@testable import Core

@Suite("Turn snapshots reused when nothing changed", .tags(.git), .scratchDirectory, .journalsCommands, .namesCommandsInFailures)
struct TurnSnapshotReuseTests {
    @Test("a turn that starts where the last one ended waits for five git processes instead of a full capture")
    func untouchedWorktreeStartsWithFive() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-begin")
        defer { fixture.repo.cleanUp() }
        let previous = try await fixture.completedTurn(1)
        let tally = SpawnTally()

        let next = try await fixture.begin(3, counting: tally)

        let after = try #require(previous.after)
        #expect(tally.count == 5, "\(tally)")
        #expect(next.before.id != after.id)
        #expect(try await fixture.tree(next.before.worktreeRef) == fixture.tree(after.worktreeRef))
        #expect(try await fixture.tree(next.before.indexRef) == fixture.tree(after.indexRef))
    }

    @Test("a turn that changed no file ends without a second full snapshot")
    func idleTurnEndsWithFive() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-finish")
        defer { fixture.repo.cleanUp() }
        let begun = try await fixture.begin(1)
        let tally = SpawnTally()

        let finished = try await fixture.finish(begun, counting: tally)

        let after = try #require(finished.after)
        #expect(tally.count == 5, "\(tally)")
        #expect(try await fixture.service.diff(finished, cwd: fixture.repo.path).isEmpty)
        try await Git.deleteSnapshot(begun.before, in: fixture.repo.path)
        try fixture.repo.write("kept.txt", "later\n")
        try await Git.restoreSnapshot(after, in: fixture.repo.path)
        #expect(fixture.repo.read("kept.txt") == "committed\n")
    }

    @Test("a run of idle turns keeps reusing, from the newest snapshot")
    func idleTurnsKeepReusing() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-chain")
        defer { fixture.repo.cleanUp() }
        _ = try await fixture.completedTurn(1)
        _ = try await fixture.completedTurn(3, writing: "second.txt")
        let starts = SpawnTally()
        let ends = SpawnTally()

        let begun = try await fixture.begin(5, counting: starts)
        _ = try await fixture.finish(begun, counting: ends)

        #expect(starts.count == 5, "\(starts)")
        #expect(ends.count == 5, "\(ends)")
        #expect(try await fixture.files(begun.before.worktreeRef).contains("second.txt"))
        #expect(try fixture.reuseFiles().count == 2)
    }

    @Test("an owner's edit between turns is captured, and undoing the next turn keeps it", arguments: ["edit", "create", "delete", "chmod"])
    func ownerEditBetweenTurns(_ edit: String) async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-owner-\(edit)")
        defer { fixture.repo.cleanUp() }
        _ = try await fixture.completedTurn(1)
        switch edit {
        case "edit": try fixture.repo.write("kept.txt", "owner\n")
        case "create": try fixture.repo.write("owner.txt", "owner\n")
        case "delete": try FileManager.default.removeItem(atPath: fixture.repo.path + "/gone.txt")
        default: try await Shell.check("chmod", ["+x", "kept.txt"], cwd: fixture.repo.path)
        }
        let expected = try await Git.captureSnapshot(in: fixture.repo.path, sessionID: .new())
        let tally = SpawnTally()

        let next = try await fixture.begin(3, counting: tally)

        #expect(tally.count > 5, "\(tally)")
        #expect(try await fixture.tree(next.before.worktreeRef) == fixture.tree(expected.worktreeRef))
        try fixture.repo.write("kept.txt", "agent\n")
        try fixture.repo.write("agent.txt", "turn 3\n")
        try await Git.restoreSnapshot(next.before, in: fixture.repo.path)
        let restored = try await Git.captureSnapshot(in: fixture.repo.path, sessionID: .new())
        #expect(try await fixture.tree(restored.worktreeRef) == fixture.tree(expected.worktreeRef))
    }

    @Test("staging a file between turns takes a new snapshot and undo restores what was staged")
    func ownerStagesBetweenTurns() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-staged")
        defer { fixture.repo.cleanUp() }
        try fixture.repo.write("kept.txt", "staged\n")
        let previous = try await fixture.completedTurn(1)
        try await Shell.check("git", ["add", "kept.txt"], cwd: fixture.repo.path)

        let next = try await fixture.begin(3)

        let after = try #require(previous.after)
        #expect(try await fixture.tree(next.before.indexRef) != fixture.tree(after.indexRef))
        try await Shell.check("git", ["reset", "-q", "kept.txt"], cwd: fixture.repo.path)
        try await Git.restoreSnapshot(next.before, in: fixture.repo.path)
        #expect(try await Shell.check("git", ["show", ":kept.txt"], cwd: fixture.repo.path).stdout == "staged\n")
    }

    @Test("a snapshot whose refs were retired is taken again rather than reused")
    func retiredPreviousIsCapturedAgain() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-retired")
        defer { fixture.repo.cleanUp() }
        let previous = try await fixture.completedTurn(1)
        try await Git.deleteSnapshot(try #require(previous.after), in: fixture.repo.path)
        let tally = SpawnTally()

        let next = try await fixture.begin(3, counting: tally)

        #expect(tally.count > 5, "\(tally)")
        try fixture.repo.write("agent.txt", "later\n")
        try await Git.restoreSnapshot(next.before, in: fixture.repo.path)
        #expect(fixture.repo.read("agent.txt") == "turn 1\n")
    }
}
