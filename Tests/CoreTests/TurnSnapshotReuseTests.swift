import Foundation
import Testing
@testable import Core

@Suite("Turn snapshots reused when nothing changed", .tags(.git), .scratchDirectory)
struct TurnSnapshotReuseTests {
    private struct Fixture {
        let repo: TempRepo
        let service: TurnCheckpointStore
        let session = SessionID.new()
    }

    private func fixture(_ label: String) async throws -> Fixture {
        let repo = try await TempRepo()
        try repo.write("kept.txt", "committed\n")
        try repo.write("gone.txt", "committed\n")
        try await repo.commit("Initial")
        return Fixture(repo: repo, service: TurnCheckpointStore(store: try makeTestStore(label)))
    }

    private func completedTurn(_ fixture: Fixture, startSeq: Int) async throws -> TurnCheckpoint {
        let begun = try await fixture.service.begin(sessionID: fixture.session, cwd: fixture.repo.path, startSeq: startSeq)
        try fixture.repo.write("agent.txt", "turn \(startSeq)\n")
        return try await fixture.service.finish(
            id: begun.id, sessionID: fixture.session, cwd: fixture.repo.path, endSeq: startSeq + 1
        )
    }

    private func tree(_ ref: String, in repo: TempRepo) async throws -> String {
        try await Shell.check("git", ["rev-parse", ref + "^{tree}"], cwd: repo.path).trimmed
    }

    @Test("a turn that starts where the last one ended waits for three git processes instead of fifteen")
    func untouchedWorktreeStartsWithThree() async throws {
        let fixture = try await fixture("reuse-begin")
        defer { fixture.repo.cleanUp() }
        let previous = try await completedTurn(fixture, startSeq: 1)
        let tally = SpawnTally()

        let next = try await Shell.$spawnTally.withValue(tally) {
            try await fixture.service.begin(sessionID: fixture.session, cwd: fixture.repo.path, startSeq: 3)
        }

        let after = try #require(previous.after)
        #expect(tally.count == 3)
        #expect(next.before.id != after.id)
        #expect(try await tree(next.before.worktreeRef, in: fixture.repo) == tree(after.worktreeRef, in: fixture.repo))
        #expect(try await tree(next.before.indexRef, in: fixture.repo) == tree(after.indexRef, in: fixture.repo))
    }

    @Test("a turn that changed no file ends without a second full snapshot")
    func idleTurnEndsWithThree() async throws {
        let fixture = try await fixture("reuse-finish")
        defer { fixture.repo.cleanUp() }
        let begun = try await fixture.service.begin(sessionID: fixture.session, cwd: fixture.repo.path, startSeq: 1)
        let tally = SpawnTally()

        let finished = try await Shell.$spawnTally.withValue(tally) {
            try await fixture.service.finish(id: begun.id, sessionID: fixture.session, cwd: fixture.repo.path, endSeq: 2)
        }

        let after = try #require(finished.after)
        #expect(tally.count == 3)
        #expect(try await fixture.service.diff(finished, cwd: fixture.repo.path).isEmpty)
        try await Git.deleteSnapshot(begun.before, in: fixture.repo.path)
        try fixture.repo.write("kept.txt", "later\n")
        try await Git.restoreSnapshot(after, in: fixture.repo.path)
        #expect(fixture.repo.read("kept.txt") == "committed\n")
    }

    @Test("an owner's edit between turns is captured, and undoing the next turn keeps it", arguments: ["edit", "create", "delete", "chmod"])
    func ownerEditBetweenTurns(_ edit: String) async throws {
        let fixture = try await fixture("reuse-owner-\(edit)")
        defer { fixture.repo.cleanUp() }
        _ = try await completedTurn(fixture, startSeq: 1)
        switch edit {
        case "edit": try fixture.repo.write("kept.txt", "owner\n")
        case "create": try fixture.repo.write("owner.txt", "owner\n")
        case "delete": try FileManager.default.removeItem(atPath: fixture.repo.path + "/gone.txt")
        default: try await Shell.check("chmod", ["+x", "kept.txt"], cwd: fixture.repo.path)
        }
        let expected = try await Git.captureSnapshot(in: fixture.repo.path, sessionID: .new())
        let tally = SpawnTally()

        let next = try await Shell.$spawnTally.withValue(tally) {
            try await fixture.service.begin(sessionID: fixture.session, cwd: fixture.repo.path, startSeq: 3)
        }

        #expect(tally.count > 3)
        #expect(try await tree(next.before.worktreeRef, in: fixture.repo) == tree(expected.worktreeRef, in: fixture.repo))
        try fixture.repo.write("kept.txt", "agent\n")
        try fixture.repo.write("agent.txt", "turn 3\n")
        try await Git.restoreSnapshot(next.before, in: fixture.repo.path)
        let restored = try await Git.captureSnapshot(in: fixture.repo.path, sessionID: .new())
        #expect(try await tree(restored.worktreeRef, in: fixture.repo) == tree(expected.worktreeRef, in: fixture.repo))
    }

    @Test("staging a file between turns takes a new snapshot and undo restores what was staged")
    func ownerStagesBetweenTurns() async throws {
        let fixture = try await fixture("reuse-staged")
        defer { fixture.repo.cleanUp() }
        try fixture.repo.write("kept.txt", "staged\n")
        let previous = try await completedTurn(fixture, startSeq: 1)
        try await Shell.check("git", ["add", "kept.txt"], cwd: fixture.repo.path)

        let next = try await fixture.service.begin(sessionID: fixture.session, cwd: fixture.repo.path, startSeq: 3)

        let after = try #require(previous.after)
        #expect(try await tree(next.before.indexRef, in: fixture.repo) != tree(after.indexRef, in: fixture.repo))
        try await Shell.check("git", ["reset", "-q", "kept.txt"], cwd: fixture.repo.path)
        try await Git.restoreSnapshot(next.before, in: fixture.repo.path)
        #expect(try await Shell.check("git", ["show", ":kept.txt"], cwd: fixture.repo.path).stdout == "staged\n")
    }

    @Test("a snapshot whose refs were retired is taken again rather than reused")
    func retiredPreviousIsCapturedAgain() async throws {
        let fixture = try await fixture("reuse-retired")
        defer { fixture.repo.cleanUp() }
        let previous = try await completedTurn(fixture, startSeq: 1)
        try await Git.deleteSnapshot(try #require(previous.after), in: fixture.repo.path)
        let tally = SpawnTally()

        let next = try await Shell.$spawnTally.withValue(tally) {
            try await fixture.service.begin(sessionID: fixture.session, cwd: fixture.repo.path, startSeq: 3)
        }

        #expect(tally.count > 3)
        try fixture.repo.write("agent.txt", "later\n")
        try await Git.restoreSnapshot(next.before, in: fixture.repo.path)
        #expect(fixture.repo.read("agent.txt") == "turn 1\n")
    }
}
