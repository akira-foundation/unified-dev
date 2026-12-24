import Foundation
import Testing
@testable import Core

@Suite("Starting a card a workspace an agent started suggested", .tags(.persistence), .scratchDirectory)
struct WorkSuggestionLaunchAgentWorkspaceTests {
    private struct Fixture {
        let store: Store
        let lantern: Repo
        let almanac: Repo
        let orchestrator: Workspace
        let helper: Workspace
        let chat: Session
    }

    private func fixture(_ label: String) async throws -> Fixture {
        let store = try makeTestStore(label)
        let lantern = try await store.upsert(Repo(name: "lantern", path: "/tmp/lantern", defaultBranch: "main"))
        let almanac = try await store.upsert(Repo(name: "almanac", path: "/tmp/almanac", defaultBranch: "main"))
        let orchestrator = try await store.upsert(Workspace(
            repoID: lantern.id, name: "Importer", branch: "importer",
            path: "/tmp/lantern-importer", baseBranch: "main"
        ))
        let helper = try await store.upsert(Workspace(
            repoID: lantern.id, name: "Helper", branch: "helper",
            path: "/tmp/lantern-helper", baseBranch: "main",
            origin: .agent(parentWorkspaceID: orchestrator.id, spawnToolUseID: "toolu_helper")
        ))
        let chat = try await store.upsert(Session(workspaceID: helper.id, title: "Help"))
        return Fixture(store: store, lantern: lantern, almanac: almanac, orchestrator: orchestrator, helper: helper, chat: chat)
    }

    private func creatingRows(_ store: Store, origins: Recorded) -> WorkSuggestionLaunch {
        WorkSuggestionLaunch(
            start: { order, project, _, origin in
                origins.append(origin)
                let born = try await store.upsert(Workspace(
                    repoID: project.id, name: order.name ?? "Born", branch: "born",
                    path: "/tmp/born", baseBranch: "main", origin: origin
                ))
                return StartedWorkspaceSummary(workspaceID: born.id, name: born.name, branch: born.branch, path: born.path)
            },
            crew: { _, _, _ in .started("Started.") },
            admit: { _ in .failure(WorkSuggestionRefusal("No folder was expected.")) }
        )
    }

    private final class Recorded: @unchecked Sendable {
        var origins: [WorkspaceOrigin] = []
        func append(_ origin: WorkspaceOrigin) { origins.append(origin) }
    }

    private func suggest(_ f: Fixture, target: WorkSuggestion.Target) async throws -> WorkSuggestion {
        let admission = try await f.store.addWorkSuggestion(WorkSuggestion(
            workspaceID: f.helper.id, sessionID: f.chat.id, title: "Keep the last row",
            why: "The parser drops the last row.", prompt: "Make the parser keep the last row.", target: target
        ))
        return try #require(admission.suggestion)
    }

    @Test("New Workspace starts the work as the owner's, not as a grandchild of the workspace that suggested it", arguments: [
        true, false,
    ])
    func startsAsTheOwners(elsewhere: Bool) async throws {
        let f = try await fixture("agent-card-\(elsewhere)")
        let s = try await suggest(f, target: elsewhere ? .project(f.almanac.id) : .sameProject)
        let recorded = Recorded()

        let outcome = await creatingRows(f.store, origins: recorded).launch(s.id, as: .newWorkspace, store: f.store)

        let settled = try #require(outcome.startedSuggestion, "\(outcome)")
        guard case .startedWorkspace(let bornID, _) = settled.state else { Issue.record("\(settled.state)"); return }
        let born = try #require(try await f.store.workspace(id: bornID))
        #expect(born.origin.isOwnerClient)
        #expect(born.origin.parentWorkspaceID == nil)
        #expect(born.origin.spawnToolUseID == AgentWorkspaceOrder(
            prompt: WorkSuggestionBrief.task(from: s.prompt), name: WorkspaceName.given(s.title)
        ).spawnID(suggestion: s.id))
        #expect(try await f.store.countWorkspaces(startedBy: f.helper.id) == 0)
        #expect(try await f.store.unspentWorkspaceDoneWatches(targetWorkspaceID: born.id).map(\.watcherSessionID) == [f.chat.id])

        let bornChat = try await f.store.upsert(Session(workspaceID: born.id, title: "Keep the last row"))
        let whoami = await WhoamiTool().call(
            MCPRequest(id: .number(1), method: "whoami", params: .object([:])),
            as: BridgeIdentity(sessionID: bornChat.id, workspaceID: born.id, role: .workspace), store: f.store
        )
        let answer = try #require(JSONValue.parse(whoami.text))
        #expect(answer["created_by"]?.stringValue == "owner")
    }

    @Test("a card from a workspace the owner started still starts a child of it")
    func ownersWorkspaceStillStartsAChild() async throws {
        let f = try await fixture("agent-card-owners")
        let chat = try await f.store.upsert(Session(workspaceID: f.orchestrator.id, title: "Import"))
        let admission = try await f.store.addWorkSuggestion(WorkSuggestion(
            workspaceID: f.orchestrator.id, sessionID: chat.id, title: "Keep the last row",
            why: "Because.", prompt: "Do it.", target: .project(f.almanac.id)
        ))
        let s = try #require(admission.suggestion)
        let recorded = Recorded()

        let outcome = await creatingRows(f.store, origins: recorded).launch(s.id, as: .newWorkspace, store: f.store)

        #expect(outcome.startedSuggestion != nil, "\(outcome)")
        #expect(recorded.origins.first?.parentWorkspaceID == f.orchestrator.id)
    }

    @Test("workspace_start from an agent in that workspace is still refused, after the card started one")
    func workspaceStartStillRefused() async throws {
        let f = try await fixture("agent-card-refused")
        let s = try await suggest(f, target: .project(f.almanac.id))
        let recorded = Recorded()
        _ = await creatingRows(f.store, origins: recorded).launch(s.id, as: .newWorkspace, store: f.store)
        let startedByCard = recorded.origins.count

        let tool = WorkspaceStartTool(start: { order, project, _, origin in
            recorded.append(origin)
            return StartedWorkspaceSummary(
                workspaceID: WorkspaceID("w-never"), name: order.name ?? "Never", branch: "never", path: project.path
            )
        })
        let result = await tool.call(
            MCPRequest(id: .number(2), method: "workspace_start", params: .object([
                "prompt": .string("Make the parser keep the last row."), "project": .string("almanac"),
            ])),
            as: BridgeIdentity(sessionID: f.chat.id, workspaceID: f.helper.id, role: .workspace), store: f.store
        )

        #expect(startedByCard == 1)
        #expect(result.isError)
        #expect(result.text.contains("itself started by an agent"))
        #expect(recorded.origins.count == startedByCard)
    }

    @Test("the workspace the card started is the owner's, so its own agent may start workspaces like any other")
    func clickedWorkspaceIsNotAGrandchild() async throws {
        let f = try await fixture("agent-card-born-starts")
        let s = try await suggest(f, target: .project(f.almanac.id))
        let recorded = Recorded()
        let outcome = await creatingRows(f.store, origins: recorded).launch(s.id, as: .newWorkspace, store: f.store)
        guard case .startedWorkspace(let bornID, _)? = outcome.startedSuggestion?.state else { Issue.record("\(outcome)"); return }
        let bornChat = try await f.store.upsert(Session(workspaceID: bornID, title: "Keep the last row"))

        let tool = WorkspaceStartTool(start: { order, project, _, origin in
            recorded.append(origin)
            return StartedWorkspaceSummary(
                workspaceID: WorkspaceID("w-child"), name: order.name ?? "Child", branch: "child", path: project.path
            )
        })
        let result = await tool.call(
            MCPRequest(id: .number(3), method: "workspace_start", params: .object([
                "prompt": .string("Write the release note."),
            ])),
            as: BridgeIdentity(sessionID: bornChat.id, workspaceID: bornID, role: .workspace), store: f.store
        )

        #expect(!result.isError, "\(result.text)")
        #expect(recorded.origins.last?.parentWorkspaceID == bornID)
    }
}
