import Foundation
import Testing
@testable import Core

@Suite("The notice that an interrupted rewind blocks a workspace", .scratchDirectory)
struct RewindHoldsTests {
    private let workspaceID = WorkspaceID("w")
    private let rewound = SessionID("rewound")
    private let first = SessionID("first")
    private let second = SessionID("second")

    private func journal(in sessionID: SessionID) -> CheckpointRewind {
        CheckpointRewind(
            checkpoint: TurnCheckpoint(
                sessionID: sessionID, startSeq: 1, before: GitSnapshot(sessionID: sessionID)
            ),
            recovery: nil, restoringFiles: false
        )
    }

    @Test("Two refused chats lose the notice when the rewind is resolved in a third")
    func clearsEveryRefusedChat() {
        var holds = RewindHolds()
        holds.block(workspaceID, by: journal(in: rewound))
        #expect(holds.blockingChat(for: first, in: workspaceID) == rewound)
        #expect(holds.blockingChat(for: second, in: workspaceID) == rewound)

        holds.settle(workspaceID)

        #expect(!holds.holds(workspaceID))
        #expect(holds.blockingChat(for: first, in: workspaceID) == nil)
        #expect(holds.blockingChat(for: second, in: workspaceID) == nil)
    }

    @Test("The rewound chat is held without being sent to itself")
    func ownsItsOwnRewind() {
        var holds = RewindHolds()
        holds.block(workspaceID, by: journal(in: rewound))

        #expect(holds.holds(workspaceID))
        #expect(holds.blockingChat(for: rewound, in: workspaceID) == nil)
    }

    @Test("Another workspace neither shows the notice nor is held")
    func staysInItsWorkspace() {
        var holds = RewindHolds()
        holds.block(workspaceID, by: journal(in: rewound))

        #expect(!holds.holds(WorkspaceID("other")))
        #expect(holds.blockingChat(for: first, in: WorkspaceID("other")) == nil)

        holds.settle(WorkspaceID("other"))
        holds.end(WorkspaceID("other"))

        #expect(holds.blockingChat(for: first, in: workspaceID) == rewound)
    }

    @Test("A rewind still running holds sending and is not called interrupted")
    func waitsForARunningRewind() {
        var holds = RewindHolds()
        holds.begin(workspaceID)
        #expect(holds.holds(workspaceID))
        holds.block(workspaceID, by: journal(in: rewound))
        #expect(holds.holds(workspaceID))
        #expect(holds.blockingChat(for: first, in: workspaceID) == nil)

        holds.end(workspaceID)

        #expect(holds.holds(workspaceID))
        #expect(holds.blockingChat(for: first, in: workspaceID) == rewound)
    }

    @Test("A journal read before the rewind was settled does not block the workspace again")
    func ignoresAStaleJournal() {
        let stale = journal(in: rewound)
        var holds = RewindHolds()
        holds.block(workspaceID, by: stale)
        holds.settle(workspaceID)

        holds.block(workspaceID, by: stale)
        #expect(!holds.holds(workspaceID))

        holds.block(workspaceID, by: journal(in: rewound))
        #expect(holds.blockingChat(for: first, in: workspaceID) == rewound)
    }

    @Test("A completed journal blocks nothing")
    func ignoresACompletedJournal() {
        var completed = journal(in: rewound)
        completed.stage = .complete
        var holds = RewindHolds()

        holds.block(workspaceID, by: completed)

        #expect(!holds.holds(workspaceID))
    }

    @Test("After the app reopens, the stored rewind names its chat, which cannot be closed, until it completes")
    func survivesReopening() async throws {
        let path = TestScratch.unique("rewind-holds") + ".sqlite"
        let before = try Store(path: path)
        let project = try await before.upsert(Repo(name: "rewind", path: "/tmp/rewind-holds"))
        let workspace = try await before.upsert(Workspace(
            repoID: project.id, name: "w", branch: "topic", path: "/tmp/rewind-holds", baseBranch: "main"
        ))
        let owner = try await before.upsert(Session(workspaceID: workspace.id, agentKind: .codex))
        let refused = try await before.upsert(Session(workspaceID: workspace.id, agentKind: .claudeCode))
        try await before.saveCheckpointRewind(journal(in: owner.id))

        let reopened = try Store(path: path)
        var stored = try #require(await reopened.pendingCheckpointRewind(workspaceID: workspace.id))
        var holds = RewindHolds()
        holds.block(workspace.id, by: stored)
        #expect(holds.blockingChat(for: refused.id, in: workspace.id) == owner.id)
        await #expect(throws: SnapshotFailure.self) {
            try await reopened.update(sessionID: owner.id) { $0.archivedAt = Date() }
        }

        stored.stage = .complete
        try await reopened.saveCheckpointRewind(stored)
        holds.settle(workspace.id)
        #expect(try await reopened.pendingCheckpointRewind(workspaceID: workspace.id) == nil)
        #expect(holds.blockingChat(for: refused.id, in: workspace.id) == nil)
    }
}
