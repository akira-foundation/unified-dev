import Foundation
import Testing
@testable import Core

@Suite("Where the chat that holds an interrupted rewind is opened", .scratchDirectory)
struct RecoveryChatPlaceTests {
    private func makeWorkspace() async throws -> (store: Store, workspaceID: WorkspaceID, chat: Session) {
        let store = try Store(path: TestScratch.unique("recovery-chat") + ".sqlite")
        let project = try await store.upsert(Repo(name: "rewind", path: "/tmp/recovery-chat"))
        let workspace = try await store.upsert(Workspace(
            repoID: project.id, name: "w", branch: "topic", path: "/tmp/recovery-chat", baseBranch: "main"
        ))
        let chat = try await store.upsert(Session(workspaceID: workspace.id, agentKind: .codex))
        return (store, workspace.id, chat)
    }

    private func interruptRewind(in sessionID: SessionID, of store: Store) async throws {
        try await store.saveCheckpointRewind(CheckpointRewind(
            checkpoint: TurnCheckpoint(
                sessionID: sessionID, startSeq: 1, before: GitSnapshot(sessionID: sessionID)
            ),
            recovery: nil, restoringFiles: false
        ))
    }

    @Test("A chat with a tab opens in its tab")
    func opensTheTab() async throws {
        let (store, workspaceID, chat) = try await makeWorkspace()
        let sessions = try await store.sessions(workspaceID: workspaceID)
        let stored = try #require(sessions.first)

        #expect(RecoveryChatPlace.of(chat.id, in: sessions) == .tab(stored))
    }

    @Test("A side chat has no tab to reveal, so it opens beside its parent")
    func opensASideChatBesideItsParent() async throws {
        let (store, workspaceID, chat) = try await makeWorkspace()
        let child = try await store.openSideConversation(parentID: chat.id)
        try await interruptRewind(in: child.id, of: store)
        let sessions = try await store.sessions(workspaceID: workspaceID)
        let parent = try #require(sessions.first { $0.id == chat.id })
        let side = try #require(sessions.first { $0.id == child.id })

        let strip = StripOrder.entries(sessions: TabSet.tabbable(sessions), tools: [])
        #expect(strip == [.chat(chat.id)])
        #expect(RecoveryChatPlace.of(child.id, in: sessions) == .side(side, of: parent))
    }

    @Test("A subagent's chat opens as the subagent, not as a tab")
    func opensASubagent() async throws {
        let (store, workspaceID, chat) = try await makeWorkspace()
        let member = try await store.upsert(Session(
            workspaceID: workspaceID, parentSessionID: chat.id, agentKind: .codex
        ))
        let sessions = try await store.sessions(workspaceID: workspaceID)
        let stored = try #require(sessions.first { $0.id == member.id })

        #expect(RecoveryChatPlace.of(member.id, in: sessions) == .subagent(stored))
    }

    @Test("A side chat whose parent is not listed has nowhere to open")
    func needsTheParent() async throws {
        let (store, workspaceID, chat) = try await makeWorkspace()
        let child = try await store.openSideConversation(parentID: chat.id)
        let sessions = try await store.sessions(workspaceID: workspaceID).filter { $0.id != chat.id }

        #expect(RecoveryChatPlace.of(child.id, in: sessions) == .nowhere)
        #expect(RecoveryChatPlace.of(SessionID("unknown"), in: sessions) == .nowhere)
    }

    @Test("A closed chat that still holds a rewind comes back as a tab")
    func bringsBackAClosedChat() async throws {
        let (store, workspaceID, chat) = try await makeWorkspace()
        let child = try await store.openSideConversation(parentID: chat.id)
        let closed = try await store.closeSideConversation(sessionID: child.id)
        #expect(closed)
        try await interruptRewind(in: child.id, of: store)
        let before = try await store.sessions(workspaceID: workspaceID)
        #expect(RecoveryChatPlace.of(child.id, in: before) == .nowhere)

        let reopened = try #require(await store.reopenRewoundChat(sessionID: child.id))

        let after = try await store.sessions(workspaceID: workspaceID)
        let stored = try #require(after.first { $0.id == child.id })
        #expect(reopened.id == child.id)
        #expect(RecoveryChatPlace.of(child.id, in: after) == .tab(stored))
        #expect(try await store.pendingCheckpointRewind(workspaceID: workspaceID) != nil)
    }

    @Test("With no rewind stored there is no chat to bring back")
    func bringsBackNothing() async throws {
        let (store, workspaceID, chat) = try await makeWorkspace()

        #expect(try await store.reopenRewoundChat(sessionID: SessionID("deleted")) == nil)
        #expect(try await store.reopenRewoundChat(sessionID: chat.id) == nil)
        #expect(try await store.sessions(workspaceID: workspaceID).map(\.id) == [chat.id])
    }

    @Test("A closed chat whose rewind was completed stays closed")
    func leavesAFinishedRewindClosed() async throws {
        let (store, workspaceID, chat) = try await makeWorkspace()
        let child = try await store.openSideConversation(parentID: chat.id)
        try await interruptRewind(in: child.id, of: store)
        var finished = try #require(await store.checkpointRewind(sessionID: child.id))
        finished.stage = .complete
        try await store.saveCheckpointRewind(finished)
        let closed = try await store.closeSideConversation(sessionID: child.id)
        #expect(closed)

        #expect(try await store.reopenRewoundChat(sessionID: child.id) == nil)
        #expect(try await store.sessions(workspaceID: workspaceID).map(\.id) == [chat.id])
    }

    @Test("The side panel takes back a conversation it had let go")
    func restoresAClosedPanel() {
        let side = SessionID("side")
        var panel = SideConversationLifecycle()

        let restored = panel.restore(side)
        #expect(restored)
        #expect(panel.sessionID == side)
        #expect(panel.isShown)

        panel.hide()
        let shownAgain = panel.restore(side)
        #expect(shownAgain)
        #expect(panel.isShown)
    }

    @Test("The side panel keeps the conversation it already holds or is opening")
    func refusesToReplaceAnother() {
        var open = SideConversationLifecycle()
        let first = open.restore(SessionID("first"))
        #expect(first)
        let replaced = open.restore(SessionID("second"))
        #expect(!replaced)
        #expect(open.sessionID == SessionID("first"))

        var opening = SideConversationLifecycle()
        _ = opening.start()
        let interrupted = opening.restore(SessionID("second"))
        #expect(!interrupted)
        #expect(opening.isOpening)
    }
}
