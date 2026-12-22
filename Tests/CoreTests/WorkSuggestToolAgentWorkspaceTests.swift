import Foundation
import Testing
@testable import Core

@Suite("work_suggest from a workspace an agent started", .tags(.persistence), .scratchDirectory)
struct WorkSuggestToolAgentWorkspaceTests {
    private struct Fixture {
        let store: Store
        let identity: BridgeIdentity
    }

    private func fixture(_ label: String, startedByAnAgent: Bool) async throws -> Fixture {
        let store = try makeTestStore(label)
        let repo = try await store.upsert(Repo(name: "lantern", path: "/tmp/lantern", defaultBranch: "main"))
        _ = try await store.upsert(Repo(name: "almanac", path: "/tmp/almanac", defaultBranch: "main"))
        let parent = try await store.upsert(Workspace(
            repoID: repo.id, name: "Importer", branch: "importer",
            path: "/tmp/lantern-importer", baseBranch: "main"
        ))
        let workspace = try await store.upsert(Workspace(
            repoID: repo.id, name: "Helper", branch: "helper",
            path: "/tmp/lantern-helper", baseBranch: "main",
            origin: startedByAnAgent ? .agent(parentWorkspaceID: parent.id, spawnToolUseID: "toolu_1") : .user
        ))
        let chat = try await store.upsert(Session(workspaceID: workspace.id, title: "Help"))
        return Fixture(store: store, identity: BridgeIdentity(sessionID: chat.id, workspaceID: workspace.id, role: .workspace))
    }

    private func note(project: String?, startedByAnAgent: Bool, _ label: String) async throws -> String {
        let f = try await fixture(label, startedByAnAgent: startedByAnAgent)
        var arguments: [String: JSONValue] = [
            "title": .string("Keep the last row"),
            "why": .string("The parser drops the last row of every file."),
            "prompt": .string("Make the parser keep the last row."),
        ]
        if let project { arguments["project"] = .string(project) }
        let request = MCPRequest(id: .number(1), method: WorkSuggestTool.name, params: .object(arguments))

        let result = await WorkSuggestTool().call(request, as: f.identity, store: f.store)

        #expect(!result.isError, "\(result.text)")
        let answer = try #require(JSONValue.parse(result.text))
        return try #require(answer["note"]?.stringValue)
    }

    @Test("work in a project tells the agent the owner starts it with one press on New Workspace", arguments: [nil, "almanac"])
    func oneClickInAProject(project: String?) async throws {
        let note = try await note(project: project, startedByAnAgent: true, "suggest-agent-\(project ?? "same")")

        #expect(note.contains("you cannot start a workspace yourself with workspace_start"))
        #expect(note.contains("one press of the owner's starts the work"))
        #expect(note.contains("as a workspace of the owner's own"))
        #expect(note.contains("New Workspace"))
        #expect(note.contains("Open as Draft is there too"))
        #expect(!note.contains("cannot start a new workspace with one click"))
        #expect(note.hasSuffix("withdraw it with work_withdraw and this id if it stops making sense."))
    }

    @Test("a folder tells the agent the owner starts it with Add Project and Start")
    func folder() async throws {
        let note = try await note(project: "/tmp/tidewater", startedByAnAgent: true, "suggest-agent-folder")

        #expect(note.contains("one press of the owner's starts the work"))
        #expect(note.contains("Add Project and Start"))
        #expect(!note.contains("Open as Draft"))
    }

    @Test("a repository only on GitHub, or an orchestrator, adds nothing to the note", arguments: [
        WorkSuggestion.Target.remote("octo/parsekit"), .orchestrator(RepoID("r-almanac")),
    ])
    func nothingForRemoteOrOrchestrator(target: WorkSuggestion.Target) {
        #expect(WorkSuggestTool.cardFromAgentWorkspace(target) == nil)
    }

    @Test("a workspace the owner started says nothing about Open as Draft", arguments: [nil, "almanac", "/tmp/tidewater"])
    func ownersWorkspace(project: String?) async throws {
        let note = try await note(project: project, startedByAnAgent: false, "suggest-owner-\(project?.count ?? 0)")

        #expect(!note.contains("Open as Draft"))
        #expect(!note.contains("An agent started this workspace"))
    }
}
