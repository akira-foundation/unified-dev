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

        let rows = try await store.toolAndHandoffMessages(workspaceID: workspace.id)
        #expect(Set(rows.map(\.sessionID)) == [open.id, archived.id])
        #expect(Set(rows.map(\.kind)) == [.toolUse, .toolResult, .handoff])
        #expect(rows.count == 6)
        #expect(rows.map(\.id) == rows.map(\.id).sorted())

        let later = try await store.toolAndHandoffMessages(workspaceID: workspace.id, afterID: rows[2].id)
        #expect(later.map(\.id) == rows.dropFirst(3).map(\.id))

        let sessions = try await store.sessionsIncludingArchived(workspaceID: workspace.id)
        #expect(Set(sessions.map(\.id)) == [open.id, archived.id])
        #expect(try await store.sessions(workspaceID: workspace.id).map(\.id) == [open.id])
    }
}
