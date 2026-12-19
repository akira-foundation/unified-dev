import Foundation
import Testing
@testable import Core

@Suite("Turn snapshots not reused when a full capture would differ", .tags(.git), .scratchDirectory)
struct TurnSnapshotReuseEdgeTests {
    @Test("a file ignored between turns by a rule outside the worktree leaves the next snapshot")
    func ignoredOutsideWorktree() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-excluded")
        defer { fixture.repo.cleanUp() }
        _ = try await fixture.completedTurn(1, writing: "build.log")
        let exclude = fixture.repo.path + "/.git/info/exclude"
        let rules = (try? String(contentsOfFile: exclude, encoding: .utf8)) ?? ""
        try (rules + "\nbuild.log\n").write(toFile: exclude, atomically: true, encoding: .utf8)

        let next = try await fixture.begin(3)

        #expect(try await !fixture.files(next.before.worktreeRef).contains("build.log"))
        let rewind = try await fixture.service.prepareRewind(checkpoint: next, cwd: fixture.repo.path, restoringFiles: true)
        #expect(rewind.restoringFiles)
    }

    @Test("a rename that changes only the letter case is captured")
    func caseOnlyRename() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-case")
        defer { fixture.repo.cleanUp() }
        _ = try await fixture.completedTurn(1, writing: "Notes.txt")
        try FileManager.default.moveItem(atPath: fixture.repo.path + "/Notes.txt", toPath: fixture.repo.path + "/notes.tmp")
        try FileManager.default.moveItem(atPath: fixture.repo.path + "/notes.tmp", toPath: fixture.repo.path + "/notes.txt")

        let next = try await fixture.begin(3)

        let files = try await fixture.files(next.before.worktreeRef)
        #expect(files.contains("notes.txt"))
        #expect(!files.contains("Notes.txt"))
    }

    @Test("a worktree with no index reuses while it has none and captures once git creates one")
    func missingIndex() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-no-index")
        defer { fixture.repo.cleanUp() }
        try FileManager.default.removeItem(atPath: fixture.repo.path + "/.git/index")
        _ = try await fixture.completedTurn(1)
        let idle = SpawnTally()
        let staged = SpawnTally()

        let untouched = try await fixture.begin(3, counting: idle)
        _ = try await fixture.finish(untouched)
        try await Shell.check("git", ["add", "kept.txt"], cwd: fixture.repo.path)
        let next = try await fixture.begin(5, counting: staged)

        #expect(idle.count == 5)
        #expect(untouched.before.indexWasPresent == false)
        #expect(staged.count > 5)
        #expect(next.before.indexWasPresent == true)
    }

    @Test("a turn that starts while git holds the index lock is refused, not reused")
    func indexLocked() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-locked")
        defer { fixture.repo.cleanUp() }
        _ = try await fixture.completedTurn(1)
        FileManager.default.createFile(atPath: fixture.repo.path + "/.git/index.lock", contents: Data())

        await #expect(throws: SnapshotFailure.self) { try await fixture.begin(3) }
    }

    @Test("a turn after a rewind takes a full snapshot")
    func afterRewind() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-rewind")
        defer { fixture.repo.cleanUp() }
        let first = try await fixture.completedTurn(1)
        _ = try await fixture.completedTurn(3, writing: "second.txt")
        _ = try await fixture.service.prepareRewind(checkpoint: first, cwd: fixture.repo.path, restoringFiles: true)
        let tally = SpawnTally()

        _ = try await fixture.begin(5, counting: tally)

        #expect(tally.count > 5)
    }

    @Test("another chat's kept index is removed once abandoned and kept while recent")
    func abandonedChatsAreSwept() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-sweep")
        defer { fixture.repo.cleanUp() }
        let gitDirectory = fixture.repo.path + "/.git"
        let abandoned = "\(SnapshotReuseCache.prefix)\(SessionID.new())-\(GitSnapshotID.new())-work"
        let recent = "\(SnapshotReuseCache.prefix)\(SessionID.new())-\(GitSnapshotID.new())-work"
        for name in [abandoned, recent] {
            FileManager.default.createFile(atPath: gitDirectory + "/" + name, contents: Data())
        }
        let old = Date().addingTimeInterval(-SnapshotReuseCache.abandonedAfter - 60)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: gitDirectory + "/" + abandoned)

        _ = try await fixture.completedTurn(1)

        let remaining = try fixture.reuseFiles()
        #expect(!remaining.contains(abandoned))
        #expect(remaining.contains(recent))
    }

    @Test("a worktree whose path holds a newline is still captured and reused")
    func newlineInPath() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-newline")
        defer { fixture.repo.cleanUp() }
        let moved = TestScratch.unique("line\nbreak")
        try FileManager.default.copyItem(atPath: fixture.repo.path, toPath: moved)
        defer { try? FileManager.default.removeItem(atPath: moved) }
        let session = SessionID.new()

        let begun = try await fixture.service.begin(sessionID: session, cwd: moved, startSeq: 1)
        let finished = try await fixture.service.finish(id: begun.id, sessionID: session, cwd: moved, endSeq: 2)

        let after = try #require(finished.after)
        #expect(try await fixture.service.diff(finished, cwd: moved).isEmpty)
        try await Git.restoreSnapshot(after, in: moved)
    }
}
