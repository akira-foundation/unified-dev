import Testing
import Foundation
@testable import Core

@Suite("PullRequestProvenance store reads", .tags(.persistence), .scratchDirectory)
struct PullRequestProvenanceStoreTests {
    private func seed(_ store: Store, name: String) async throws -> Workspace {
        let repo = try await store.upsert(Repo(name: name, path: TestScratch.unique("repo-\(name)")))
        return try await store.upsert(Workspace(
            repoID: repo.id, name: name, branch: "feature/\(name)",
            path: TestScratch.unique("worktree-\(name)"), baseBranch: "main"
        ))
    }

    private func append(_ store: Store, _ session: SessionID, _ kind: MessageKind) async throws {
        try await store.appendNext(sessionID: session, kind: kind, payload: Data("{}".utf8))
    }

    @Test("the tool and handoff rows of every chat in the workspace are read, an archived chat's included, from an id on")
    func toolRowsOfTheWorkspace() async throws {
        let store = try makeTestStore("provenance")
        let workspace = try await seed(store, name: "mine")
        let other = try await seed(store, name: "other")
        let open = try await store.upsert(Session(workspaceID: workspace.id, title: "open"))
        let archived = try await store.upsert(Session(workspaceID: workspace.id, title: "archived"))
        let foreign = try await store.upsert(Session(workspaceID: other.id, title: "foreign"))
        _ = try await store.update(sessionID: archived.id) { $0.archivedAt = Date() }

        for session in [open.id, archived.id, foreign.id] {
            try await append(store, session, .user)
            try await append(store, session, .toolUse)
            try await append(store, session, .assistantText)
            try await append(store, session, .toolResult)
            try await append(store, session, .handoff)
        }

        let rows = try await store.toolUseAndHandoffMessages(workspaceID: workspace.id)
        #expect(Set(rows.map(\.sessionID)) == [open.id, archived.id])
        #expect(Set(rows.map(\.kind)) == [.toolUse, .handoff])
        #expect(rows.count == 4)
        #expect(rows.map(\.id) == rows.map(\.id).sorted())

        let later = try await store.toolUseAndHandoffMessages(workspaceID: workspace.id, afterID: rows[1].id)
        #expect(later.map(\.id) == rows.dropFirst(2).map(\.id))

        let sessions = try await store.sessionsIncludingArchived(workspaceID: workspace.id)
        #expect(Set(sessions.map(\.id)) == [open.id, archived.id])
        #expect(try await store.sessions(workspaceID: workspace.id).map(\.id) == [open.id])
    }

    private let fixture = ProvenanceFixture()

    private func store(_ store: Store, _ message: Message) async throws {
        try await store.appendNext(
            sessionID: message.sessionID, kind: message.kind, payload: message.payload, refID: message.refID,
            createdAt: message.createdAt
        )
    }

    @Test("only the results of calls that matter are read, and a deleted row starts the reading over")
    func resultsByReferenceAndDeletedRows() async throws {
        let store = try makeTestStore("provenance-results")
        let workspace = try await seed(store, name: "mine")
        let chat = try await store.upsert(Session(workspaceID: workspace.id, title: "chat"))
        let other = try await store.upsert(Session(workspaceID: workspace.id, title: "other"))
        for message in [
            fixture.toolUse(1, id: "t", command: "swift test", at: fixture.at(1), session: chat.id),
            fixture.toolResult(2, id: "t", text: "ok", at: fixture.at(2), session: chat.id),
            fixture.toolUse(3, id: "r", command: "cat big.log", at: fixture.at(3), session: chat.id),
            fixture.toolResult(4, id: "r", text: "lots", at: fixture.at(4), session: chat.id),
            fixture.toolUse(1, id: "u", command: "make test", at: fixture.at(5), session: other.id),
        ] { try await self.store(store, message) }

        let first = try await PullRequestProvenance.catchUp(TranscriptToolLedger(), workspace: workspace, store: store)
        #expect(first.recorded.map(\.command) == ["swift test", "make test"])
        #expect(first.recorded.first?.result?.isError == false)
        #expect(first.awaitingResults == [other.id: ["u"]])
        #expect(try await store.toolResults(sessionID: chat.id, toolUseIDs: ["t"]).count == 1)

        try await store.deleteSession(id: other.id)
        let again = try await PullRequestProvenance.catchUp(first, workspace: workspace, store: store)
        #expect(again.recorded.map(\.command) == ["swift test"])
    }
}
