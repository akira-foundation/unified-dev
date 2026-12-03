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

    @Test("work in another project tells the agent the card needs Open as Draft and is not one click")
    func anotherProject() async throws {
        let note = try await note(project: "almanac", startedByAnAgent: true, "suggest-agent-project")

        #expect(note.contains("cannot start a new workspace with one click"))
        #expect(note.contains("Open as Draft"))
        #expect(note.contains("Do not tell the owner the card starts the work with a click"))
    }

    @Test("work in this project names Here and Open as Draft as the two ways the card starts it")
    func sameProject() async throws {
        let note = try await note(project: nil, startedByAnAgent: true, "suggest-agent-same")

        #expect(note.contains("cannot start a new workspace with one click"))
        #expect(note.contains("Here"))
        #expect(note.contains("Open as Draft"))
    }

    @Test("a folder tells the agent the owner has to add it with Add Project")
    func folder() async throws {
        let note = try await note(project: "/tmp/tidewater", startedByAnAgent: true, "suggest-agent-folder")

        #expect(note.contains("Add Project"))
        #expect(note.contains("Do not tell the owner the card starts the work with a click"))
    }

    @Test("a workspace the owner started says nothing about Open as Draft", arguments: [nil, "almanac", "/tmp/tidewater"])
    func ownersWorkspace(project: String?) async throws {
        let note = try await note(project: project, startedByAnAgent: false, "suggest-owner-\(project?.count ?? 0)")

        #expect(!note.contains("Open as Draft"))
        #expect(!note.contains("An agent started this workspace"))
    }
}
