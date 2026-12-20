import Foundation
import Testing
@testable import Core

@Suite("WorkspaceDefaults across archive, restore and deletion", .tags(.persistence), .scratchDirectory)
struct WorkspaceDefaultsLifecycleTests {
    private struct Fixture {
        let store: Store
        let repo: Repo
        let workspace: Workspace
        let session: Session
        let name: String
        let defaults: UserDefaults
    }

    private func fixture(_ label: String) async throws -> Fixture {
        let store = try makeTestStore(label)
        let repo = try await store.upsert(Repo(name: "r", path: "/tmp/r"))
        let workspace = try await store.upsert(Workspace(
            repoID: repo.id, name: "w", branch: "b", path: "/tmp/w", baseBranch: "main"
        ))
        let session = try await store.upsert(Session(workspaceID: workspace.id, title: "S", model: "opus"))
        let (name, defaults) = TestDefaults.make(label)
        try seed(workspace.id, session: session.id, in: defaults)
        return Fixture(store: store, repo: repo, workspace: workspace, session: session, name: name, defaults: defaults)
    }

    private func seed(_ workspace: WorkspaceID, session: SessionID, in defaults: UserDefaults) throws {
        let term = "\(workspace)-term"
        let tabs = #"[{"id":"\#(term)","workspaceID":"\#(workspace)","kind":"terminal","title":"T"}]"#
        defaults.set(Data(tabs.utf8), forKey: TabDefaults.tabListKey(workspace))
        let strip: [PaneContent] = [.chat(session), .tool(term)]
        defaults.set(try JSONEncoder().encode(strip), forKey: TabDefaults.stripKey(workspace))
        defaults.set("v1|a", forKey: TabDefaults.splitKey(term))
        defaults.set(Data("x".utf8), forKey: TabDefaults.tabKey(session.rawValue))
        defaults.set("terminal", forKey: WorkspaceStartMode.defaultsKey(workspaceID: workspace))
    }

    private func keys(_ fixture: Fixture) -> Set<String> {
        Set(DefaultsSnapshot.own(UserDefaults.standard, name: fixture.name).keys)
    }

    private func settle(_ fixture: Fixture, sessions: [WorkspaceID: [SessionID]]) async {
        for id in await WorkspaceDefaults.gone([fixture.workspace.id], from: fixture.store) {
            WorkspaceDefaults.forget(id, sessions: sessions[id] ?? [], in: fixture.defaults)
        }
    }

    private func closedChat(_ fixture: Fixture) async throws -> SessionID {
        let chat = try await fixture.store.upsert(Session(workspaceID: fixture.workspace.id, title: "C", model: "opus"))
        _ = try await fixture.store.update(sessionID: chat.id) { $0.archivedAt = Date() }
        fixture.defaults.set(Data("x".utf8), forKey: TabDefaults.tabKey(chat.id.rawValue))
        return chat.id
    }

    private func archive(_ fixture: Fixture) async throws {
        _ = try await fixture.store.update(workspaceID: fixture.workspace.id) { $0.archive() }
    }

    private func clean(_ fixture: Fixture) {
        UserDefaults.standard.removePersistentDomain(forName: fixture.name)
    }

    @Test("archiving keeps every key the workspace owns")
    func archiveKeeps() async throws {
        let fixture = try await fixture("archive-keeps")
        defer { clean(fixture) }
        let before = keys(fixture)

        try await archive(fixture)
        await settle(fixture, sessions: [:])

        #expect(await WorkspaceDefaults.gone([fixture.workspace.id], from: fixture.store).isEmpty)
        #expect(keys(fixture) == before)
        #expect(before.count == 5)
    }

    @Test("a restored workspace finds its tabs, strip, splits and opening mode where it left them")
    func restoreFinds() async throws {
        let fixture = try await fixture("restore-finds")
        defer { clean(fixture) }
        let before = keys(fixture)

        try await archive(fixture)
        await settle(fixture, sessions: [:])
        _ = try await fixture.store.update(workspaceID: fixture.workspace.id) {
            $0.restore(to: "/tmp/w", hasSetupScript: false)
        }

        let owned = WorkspaceDefaults.owned(
            by: fixture.workspace.id, sessions: [fixture.session.id], in: fixture.defaults
        )
        #expect(owned == before)
        #expect(fixture.defaults.string(forKey: WorkspaceStartMode.defaultsKey(workspaceID: fixture.workspace.id))
            == "terminal")
    }

    @Test("deleting an archived workspace for good clears its keys, the arrangement of its chats included")
    func deleteClears() async throws {
        let fixture = try await fixture("delete-clears")
        defer { clean(fixture) }
        let closed = try await closedChat(fixture)
        try await archive(fixture)

        let sessions = await WorkspaceDefaults.sessions(of: [fixture.workspace.id], in: fixture.store)
        let removed = try await fixture.store.deleteArchivedWorkspaces(ids: [fixture.workspace.id])
        await settle(fixture, sessions: sessions)

        #expect(removed == [fixture.workspace.id])
        #expect(Set(sessions[fixture.workspace.id] ?? []) == [fixture.session.id, closed])
        #expect(keys(fixture).isEmpty)
    }

    @Test("removing the project clears the keys of its workspaces, archived ones included")
    func projectRemovalClears() async throws {
        let fixture = try await fixture("project-clears")
        defer { clean(fixture) }
        _ = try await closedChat(fixture)
        try await archive(fixture)

        let sessions = await WorkspaceDefaults.sessions(of: [fixture.workspace.id], in: fixture.store)
        try await fixture.store.deleteRepo(id: fixture.repo.id)
        await settle(fixture, sessions: sessions)

        #expect(keys(fixture).isEmpty)
    }

    @Test("the launch sweep spares an archived workspace and takes one that is no longer in the database")
    func sweepSparesArchived() async throws {
        let fixture = try await fixture("sweep-archived")
        defer { clean(fixture) }
        let deleted = WorkspaceID("deleted")
        try seed(deleted, session: SessionID("deleted-chat"), in: fixture.defaults)
        try await archive(fixture)
        let before = keys(fixture)

        let rows = try await fixture.store.workspaces(includeArchived: true)
        let swept = WorkspaceDefaults.sweep(
            keeping: WorkspaceDefaults.existing(rows), keys: before, in: fixture.defaults
        )

        #expect(swept == [deleted])
        #expect(keys(fixture) == WorkspaceDefaults.owned(
            by: fixture.workspace.id, sessions: [fixture.session.id], in: fixture.defaults
        ))
        #expect(keys(fixture).count == 5)
    }
}
