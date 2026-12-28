import Foundation
import Testing
@testable import Core

@Suite("The messages held back while a rewind blocks a workspace", .scratchDirectory)
struct RewindHeldMessagesTests {
    private struct World {
        let store: Store
        let workspaceID: WorkspaceID
        let rewound: SessionID
        let first: SessionID
        let second: SessionID
    }

    private func makeWorld() async throws -> World {
        let store = try Store(path: TestScratch.unique("rewind-held") + ".sqlite")
        let project = try await store.upsert(Repo(name: "rewind", path: "/tmp/rewind-held"))
        let workspace = try await store.upsert(Workspace(
            repoID: project.id, name: "w", branch: "topic", path: "/tmp/rewind-held", baseBranch: "main"
        ))
        let rewound = try await store.upsert(Session(workspaceID: workspace.id, agentKind: .codex))
        let first = try await store.upsert(Session(workspaceID: workspace.id, agentKind: .codex))
        let second = try await store.upsert(Session(workspaceID: workspace.id, agentKind: .codex))
        return World(
            store: store, workspaceID: workspace.id, rewound: rewound.id, first: first.id, second: second.id
        )
    }

    private func journal(in world: World) -> CheckpointRewind {
        CheckpointRewind(
            checkpoint: TurnCheckpoint(
                sessionID: world.rewound, startSeq: 1, before: GitSnapshot(sessionID: world.rewound)
            ),
            recovery: nil, restoringFiles: false
        )
    }

    @discardableResult
    private func queue(_ body: String, in chat: SessionID, of world: World) async throws -> DeliveryID {
        try await world.store.enqueueDelivery(Delivery(targetSessionID: chat, body: body)).id
    }

    private func send(from chats: [SessionID], in world: World) async throws -> [String] {
        var sent: [String] = []
        for chat in chats {
            let pending = try await world.store.pendingDeliveries(sessionID: chat)
            for delivery in Delivery.deliverable(from: pending, hold: .none, on: .codex)
            where try await world.store.claimDelivery(id: delivery.id) {
                try await world.store.beginDeliveryDispatch(id: delivery.id)
                try await world.store.acceptDelivery(id: delivery.id)
                sent.append(delivery.body)
            }
        }
        return sent
    }

    @Test("One waiting chat sends what it held, in order and once")
    func releasesOneChat() async throws {
        let world = try await makeWorld()
        var holds = RewindHolds()
        holds.block(world.workspaceID, by: journal(in: world))
        try await queue("one", in: world.first, of: world)
        holds.wait(world.first, in: world.workspaceID)
        try await queue("two", in: world.first, of: world)
        holds.wait(world.first, in: world.workspaceID)

        holds.begin(world.workspaceID)
        holds.settle(world.workspaceID)
        let released = holds.end(world.workspaceID)

        #expect(released == [world.first])
        #expect(try await send(from: released, in: world) == ["one", "two"])
        #expect(try await send(from: released, in: world).isEmpty)
        let again = holds.end(world.workspaceID)
        #expect(again.isEmpty)
    }

    @Test("Several waiting chats are released together, in the order they were refused")
    func releasesSeveralChats() async throws {
        let world = try await makeWorld()
        var holds = RewindHolds()
        holds.block(world.workspaceID, by: journal(in: world))
        try await queue("from the second", in: world.second, of: world)
        holds.wait(world.second, in: world.workspaceID)
        try await queue("from the first", in: world.first, of: world)
        holds.wait(world.first, in: world.workspaceID)

        holds.begin(world.workspaceID)
        holds.settle(world.workspaceID)
        let released = holds.end(world.workspaceID)

        #expect(released == [world.second, world.first])
        #expect(try await send(from: released, in: world) == ["from the second", "from the first"])
    }

    @Test("A message taken back while it waited is not sent")
    func skipsWithdrawnMessages() async throws {
        let world = try await makeWorld()
        var holds = RewindHolds()
        holds.block(world.workspaceID, by: journal(in: world))
        let withdrawn = try await queue("taken back to edit", in: world.first, of: world)
        try await queue("still wanted", in: world.first, of: world)
        holds.wait(world.first, in: world.workspaceID)
        let removed = try await world.store.cancelDelivery(id: withdrawn)
        #expect(removed)

        holds.settle(world.workspaceID)
        let released = holds.end(world.workspaceID)

        #expect(try await send(from: released, in: world) == ["still wanted"])
    }

    @Test("A chat stopped by hand or by its own rewind does not join the ones waiting", arguments: [
        ChatStop.byOwner, .byRewind,
    ])
    func leavesStoppedChats(stop: ChatStop) {
        let workspaceID = WorkspaceID("w")
        var holds = RewindHolds()
        holds.begin(workspaceID)
        holds.wait(SessionID("stopped"), in: workspaceID, stop: stop)
        holds.wait(SessionID("asked"), in: workspaceID, stop: .byOwnerForCanvasComments)

        let released = holds.end(workspaceID)

        #expect(released == [SessionID("asked")])
    }

    @Test("A chat whose queue the rewind never refused is left alone")
    func leavesUnrelatedQueues() async throws {
        let world = try await makeWorld()
        try await queue("the agent would not start", in: world.first, of: world)
        var holds = RewindHolds()
        holds.wait(world.first, in: world.workspaceID)
        holds.begin(world.workspaceID)

        let released = holds.end(world.workspaceID)

        #expect(released.isEmpty)
    }

    @Test("An attempt that leaves the rewind unresolved releases nobody, and the next one does")
    func waitsForTheRewindToSettle() async throws {
        let world = try await makeWorld()
        var holds = RewindHolds()
        holds.block(world.workspaceID, by: journal(in: world))
        holds.wait(world.first, in: world.workspaceID)

        holds.begin(world.workspaceID)
        let failed = holds.end(world.workspaceID)
        #expect(failed.isEmpty)

        holds.begin(world.workspaceID)
        holds.settle(world.workspaceID)
        let released = holds.end(world.workspaceID)
        #expect(released == [world.first])
    }

    @Test("A rewind found to be gone when its chat is opened releases the chats that waited")
    func releasesWhenNoRewindIsStored() async throws {
        let world = try await makeWorld()
        var holds = RewindHolds()
        holds.block(world.workspaceID, by: journal(in: world))
        try await queue("held", in: world.first, of: world)
        holds.wait(world.first, in: world.workspaceID)
        #expect(try await world.store.reopenRewoundChat(sessionID: world.rewound) == nil)
        let early = holds.releaseWaiting(in: world.workspaceID)
        #expect(early.isEmpty)

        holds.settle(world.workspaceID)
        let released = holds.releaseWaiting(in: world.workspaceID)

        #expect(released == [world.first])
        #expect(try await send(from: released, in: world) == ["held"])
        let again = holds.releaseWaiting(in: world.workspaceID)
        #expect(again.isEmpty)
    }

    @Test("Settling while another rewind runs releases nobody until that one ends")
    func waitsForTheRunningRewind() {
        let workspaceID = WorkspaceID("w")
        var holds = RewindHolds()
        holds.begin(workspaceID)
        holds.wait(SessionID("held"), in: workspaceID)

        holds.settle(workspaceID)
        let early = holds.releaseWaiting(in: workspaceID)
        #expect(early.isEmpty)

        let released = holds.end(workspaceID)
        #expect(released == [SessionID("held")])
    }

    @Test("Resolving one workspace releases nobody in another")
    func staysInItsWorkspace() {
        var holds = RewindHolds()
        holds.begin(WorkspaceID("one"))
        holds.begin(WorkspaceID("two"))
        holds.wait(SessionID("a"), in: WorkspaceID("one"))
        holds.wait(SessionID("b"), in: WorkspaceID("two"))

        let released = holds.end(WorkspaceID("one"))

        #expect(released == [SessionID("a")])
        #expect(holds.holds(WorkspaceID("two")))
    }

    @Test("Messages still waiting do not refuse the recovery that would release them")
    func recoversOverWaitingMessages() async throws {
        let world = try await makeWorld()
        let id = try await queue("held", in: world.first, of: world)
        let waiting = try await world.store.pendingDeliveries(sessionID: world.first)
        #expect(waiting.count == 1)
        #expect(RewindHolds.allowsRecovery(over: waiting))

        let claimed = try await world.store.claimDelivery(id: id)
        #expect(claimed)
        try await world.store.beginDeliveryDispatch(id: id)
        let unconfirmed = try await world.store.pendingDeliveries(sessionID: world.first)
        #expect(unconfirmed.count == 1)
        #expect(!RewindHolds.allowsRecovery(over: unconfirmed))

        let comment = Delivery(
            targetSessionID: world.first, kind: .canvasComment, body: "a note on the canvas", state: .uncertain
        )
        #expect(RewindHolds.allowsRecovery(over: [comment]))
    }
}
