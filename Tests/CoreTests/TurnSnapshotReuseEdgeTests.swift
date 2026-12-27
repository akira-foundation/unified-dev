import Foundation
import Testing
@testable import Core

@Suite("Turn snapshots not reused when a full capture would differ", .tags(.git), .scratchDirectory, .journalsCommands, .namesCommandsInFailures)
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

    @Test("a file the repository already tracks and ignores does not stop reuse")
    func trackedIgnoredFileStillReuses() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-tracked-ignored")
        defer { fixture.repo.cleanUp() }
        try fixture.repo.write("tracked.log", "committed\n")
        try await fixture.repo.commit("Track a log")
        try fixture.repo.write(".git/info/exclude", "*.log\n")
        _ = try await fixture.completedTurn(1)
        let tally = SpawnTally()

        let next = try await fixture.begin(3, counting: tally)

        #expect(tally.count == 5, "\(tally)")
        #expect(try await fixture.files(next.before.worktreeRef).contains("tracked.log"))
    }

    @Test("an edit is seen after an idle turn in a repository that ignores stat data")
    func ignoreStatRepository() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-ignore-stat")
        defer { fixture.repo.cleanUp() }
        try await Shell.check("git", ["config", "core.ignoreStat", "true"], cwd: fixture.repo.path)
        _ = try await fixture.completedTurn(1, writing: "new.txt")
        let idle = try await fixture.finish(try await fixture.begin(3))

        let begun = try await fixture.begin(5)
        try fixture.repo.write("new.txt", "edited\n")
        try fixture.repo.write("kept.txt", "edited\n")
        let finished = try await fixture.finish(begun)

        #expect(idle.after != nil)
        let patch = try await fixture.service.diff(finished, cwd: fixture.repo.path)
        #expect(patch.contains("+edited"))
        #expect(DiffParser.parse(patch).count == 2)
    }

    @Test("reusing a snapshot leaves the kept work index dated as git wrote it")
    func workIndexDateUntouched() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-work-date")
        defer { fixture.repo.cleanUp() }
        _ = try await fixture.completedTurn(1)
        let written = try workIndexDate(fixture)

        _ = try await fixture.begin(3)

        #expect(try workIndexDate(fixture) == written)
    }

    private func workIndexDate(_ fixture: TurnSnapshotReuseFixture) throws -> Date? {
        let work = try #require(try fixture.reuseFiles().first { $0.hasSuffix("-work") })
        let attributes = try FileManager.default.attributesOfItem(atPath: fixture.repo.path + "/.git/" + work)
        return attributes[.modificationDate] as? Date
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

        #expect(idle.count == 5, "\(idle)")
        #expect(untouched.before.indexWasPresent == false)
        #expect(staged.count > 5, "\(staged)")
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

        #expect(tally.count > 5, "\(tally)")
    }

    @Test("another chat's kept index is removed once abandoned and kept while recent")
    func abandonedChatsAreSwept() async throws {
        let fixture = try await TurnSnapshotReuseFixture("reuse-sweep")
        defer { fixture.repo.cleanUp() }
        let gitDirectory = fixture.repo.path + "/.git"
        let abandoned = "\(SnapshotReuseCache.prefix)\(SessionID.new())-\(GitSnapshotID.new())-work"
        let recent = "\(SnapshotReuseCache.prefix)\(SessionID.new())-\(GitSnapshotID.new())-work"
        let usedPair = "\(SnapshotReuseCache.prefix)\(SessionID.new())-\(GitSnapshotID.new())"
        for name in [abandoned, recent, usedPair + "-work", usedPair + "-index"] {
            FileManager.default.createFile(atPath: gitDirectory + "/" + name, contents: Data())
        }
        let old = Date().addingTimeInterval(-SnapshotReuseCache.abandonedAfter - 60)
        for name in [abandoned, usedPair + "-work"] {
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: gitDirectory + "/" + name)
        }

        _ = try await fixture.completedTurn(1)

        let remaining = try fixture.reuseFiles()
        #expect(!remaining.contains(abandoned))
        #expect(remaining.contains(recent))
        #expect(remaining.contains(usedPair + "-work"))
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
