import Foundation
import Testing
@testable import Core

@Suite("A rewind whose cleanup fails after the conversation is cut", .scratchDirectory)
struct RewindCleanupFailureTests {
    private struct Turn {
        let body: String
        let checkpoint: TurnCheckpoint
    }

    private struct World {
        let repo: TempRepo
        let path: String
        let store: Store
        let service: TurnCheckpointStore
        let sessionID: SessionID
    }

    private func makeWorld() async throws -> World {
        let repo = try await TempRepo()
        try repo.write("file.txt", "first")
        let path = TestScratch.unique("rewind-cleanup") + ".sqlite"
        let store = try Store(path: path)
        let project = try await store.upsert(Repo(name: "rewind", path: repo.path))
        let workspace = try await store.upsert(Workspace(
            repoID: project.id, name: "w", branch: "topic", path: repo.path, baseBranch: "main"
        ))
        let session = try await store.upsert(Session(workspaceID: workspace.id, agentKind: .codex))
        return World(
            repo: repo, path: path, store: store, service: TurnCheckpointStore(store: store), sessionID: session.id
        )
    }

    private func send(_ body: String, in world: World) async throws -> Turn {
        let delivery = Delivery(targetSessionID: world.sessionID, body: body)
        _ = try await world.store.enqueueDelivery(delivery)
        let claimed = try await world.store.claimDelivery(id: delivery.id)
        #expect(claimed)
        try await world.store.beginDeliveryDispatch(id: delivery.id)
        try await world.store.acceptDelivery(id: delivery.id, providerTurnID: body)
        let seq = try #require(await world.store.delivery(id: delivery.id)?.deliveredSeq)
        try world.repo.write("file.txt", body)
        let checkpoint = try await world.service.begin(sessionID: world.sessionID, cwd: world.repo.path, startSeq: seq)
        return Turn(body: body, checkpoint: checkpoint)
    }

    private func revertProvider(to turn: Turn, in world: World) async throws -> CheckpointRewind {
        _ = try await world.store.prepareTranscriptRewind(turn.checkpoint)
        var journal = try await world.service.prepareRewind(
            checkpoint: turn.checkpoint, cwd: world.repo.path, restoringFiles: false
        )
        journal.stage = .providerReverted
        try await world.service.markRewind(journal)
        return journal
    }

    private func refusingWrites(to key: String, in world: World, _ work: () async throws -> Void) async throws {
        let database = try SQLiteDatabase(path: world.path)
        try database.execute("""
            CREATE TRIGGER refuse_write BEFORE INSERT ON settings WHEN NEW.key = '\(key).\(world.sessionID)'
            BEGIN SELECT RAISE(ABORT, 'refused'); END
            """)
        try await work()
        try database.execute("DROP TRIGGER refuse_write")
    }

    private func cutThenFailCleanup(_ journal: CheckpointRewind, in world: World) async throws {
        _ = try await world.store.completeTranscriptRewind(sessionID: world.sessionID)
        try await refusingWrites(to: "turn.checkpoints", in: world) {
            await #expect(throws: SQLiteError.self) {
                try await world.service.removeAfter(
                    sessionID: world.sessionID, seq: journal.checkpoint.startSeq, cwd: world.repo.path
                )
            }
        }
    }

    private func hasSnapshot(_ snapshot: GitSnapshot, in world: World) async throws -> Bool {
        try await Shell.run("git", ["rev-parse", "--verify", snapshot.rawIndexRef], cwd: world.repo.path).ok
    }

    @Test("The rewind is settled, and its message is in the draft once")
    func settlesAfterTheCut() async throws {
        let world = try await makeWorld()
        defer { world.repo.cleanUp() }
        let turn = try await send("Make the title red", in: world)
        let journal = try await revertProvider(to: turn, in: world)
        try await cutThenFailCleanup(journal, in: world)

        let pending = await world.service.recordFailure("refused", of: journal)

        #expect(pending == nil)
        #expect(try await world.store.checkpointRewind(sessionID: world.sessionID)?.stage == .complete)
        await #expect(throws: SnapshotFailure.self) { try await world.service.markRewind(journal) }
        _ = try await world.store.completeTranscriptRewind(sessionID: world.sessionID)
        #expect(try await world.store.draft(sessionID: world.sessionID) == turn.body)
    }

    @Test("The snapshots the failed cleanup left are removed by the next one")
    func cleansUpLater() async throws {
        let world = try await makeWorld()
        defer { world.repo.cleanUp() }
        let first = try await send("Make the title red", in: world)
        let second = try await send("Now make it blue", in: world)
        let journal = try await revertProvider(to: first, in: world)
        try await cutThenFailCleanup(journal, in: world)
        #expect(try await hasSnapshot(second.checkpoint.before, in: world))

        try await world.service.cleanupRetired(sessionID: world.sessionID, cwd: world.repo.path)

        #expect(try await !hasSnapshot(second.checkpoint.before, in: world))
        #expect(try await hasSnapshot(first.checkpoint.before, in: world))
        #expect(try await world.store.turnCheckpoints(sessionID: world.sessionID).isEmpty)
    }

    @Test("A second rewind in the same chat runs to the end")
    func rewindsAgain() async throws {
        let world = try await makeWorld()
        defer { world.repo.cleanUp() }
        let journal = try await revertProvider(to: send("Make the title red", in: world), in: world)
        try await cutThenFailCleanup(journal, in: world)
        _ = await world.service.recordFailure("refused", of: journal)
        try await world.store.saveDraft(sessionID: world.sessionID, body: "")

        let next = try await send("Make the footer green", in: world)
        _ = try await revertProvider(to: next, in: world)
        let restored = try await world.store.completeTranscriptRewind(sessionID: world.sessionID)

        #expect(restored == next.body)
        #expect(try await world.service.pendingRewind(sessionID: world.sessionID) == nil)
    }

    @Test("A failure before the cut stays recoverable from the stage the store reached")
    func staysRecoverableBeforeTheCut() async throws {
        let world = try await makeWorld()
        defer { world.repo.cleanUp() }
        let turn = try await send("Make the title red", in: world)
        let journal = try await revertProvider(to: turn, in: world)
        var stale = journal
        stale.stage = .prepared

        let pending = try #require(await world.service.recordFailure("refused", of: stale))

        #expect(pending.stage == .providerReverted)
        #expect(pending.failure == "refused")
        #expect(try await world.service.pendingRewind(sessionID: world.sessionID) == pending)
        #expect(try await world.store.draft(sessionID: world.sessionID).isEmpty)
        #expect(try await world.store.completeTranscriptRewind(sessionID: world.sessionID) == turn.body)
    }

    @Test("A rewind is not called settled when its record cannot be read")
    func keepsAnUnreadableRewindPending() async throws {
        let world = try await makeWorld()
        defer { world.repo.cleanUp() }
        let turn = try await send("Make the title red", in: world)
        let journal = try await revertProvider(to: turn, in: world)
        try await world.store.setSetting("turn.rewind.\(world.sessionID)", "unreadable")

        let pending = await world.service.recordFailure("refused", of: journal)

        #expect(pending?.token == journal.token)
        #expect(pending?.failure == "refused")
    }

    @Test("A failure that cannot be written down leaves the stored rewind as it was")
    func keepsTheStoredRewindWhenTheWriteIsRefused() async throws {
        let world = try await makeWorld()
        defer { world.repo.cleanUp() }
        let journal = try await revertProvider(to: send("Make the title red", in: world), in: world)

        try await refusingWrites(to: "turn.rewind", in: world) {
            let pending = await world.service.recordFailure("refused", of: journal)
            #expect(pending?.stage == .providerReverted)
            #expect(pending?.failure == "refused")
        }

        #expect(try await world.service.pendingRewind(sessionID: world.sessionID) == journal)
    }
}
