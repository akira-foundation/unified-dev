import Foundation
import Testing
@testable import Core

@Suite("What a suggestion card says about its profile")
struct WorkSuggestionCardDestinationTests {
    private static let studio = Profile(id: ProfileID("studio"), name: "Studio", folder: "studio", colour: "blue", symbol: "star")
    private static let lumen = Profile(id: ProfileID("lumen"), name: "Lumen", folder: "lumen", colour: "red", symbol: "sun.max")
    private static let parser = Repo(name: "parser", path: "/path/parser", profileID: lumen.id)

    private func card(_ target: WorkSuggestion.Target = .folder("/path/parser")) -> WorkSuggestion {
        WorkSuggestion(
            workspaceID: WorkspaceID("w"), sessionID: SessionID("s"), title: "T", why: "W", prompt: "P", target: target
        )
    }

    private func context(
        project: Repo? = nil, origin: Bool = true, destination: Bool = true, obstacle: WorkSuggestionReach.Obstacle? = nil,
        leads: Bool = false, question: RepositorySetupQuestion? = nil
    ) -> WorkSuggestionCard.Context {
        let reach = WorkSuggestionReach(
            origin: Self.studio, destination: Self.lumen, originIsOpen: origin, destinationIsOpen: destination,
            obstacle: obstacle, chatLeadsProject: leads
        )
        return WorkSuggestionCard.Context(
            projectName: "parser", workspaceName: "Importer", projectIsInUnifiedDev: project != nil, question: question,
            destination: WorkSuggestionDestination(
                profile: Self.lumen, project: project, choices: project == nil ? [Self.studio, Self.lumen] : [], reach: reach
            )
        )
    }

    private func titles(_ context: WorkSuggestionCard.Context) -> [String] {
        WorkSuggestionCard.offers(for: card(), in: context).map(\.title)
    }

    private func words(_ context: WorkSuggestionCard.Context) -> [String] {
        WorkSuggestionCard.notices(for: card(), in: context).map(\.text)
    }

    @Test("both profiles open")
    func bothOpen() {
        let context = context()

        #expect(titles(context) == ["Add Project and Start", "Dismiss"])
        #expect(words(context) == [
            "The new workspace will use the accounts of Lumen. " + WorkSuggestionWording.bothSidesWrite,
        ])
        #expect(WorkSuggestionCard.profileChoices(for: card(), in: context) == [Self.studio, Self.lumen])
    }

    @Test("a closed profile is named with what stops working, and offers to open it", arguments: [
        (false, true, ["Make Studio Reachable"]), (true, false, ["Make Lumen Reachable"]),
        (false, false, ["Make Lumen Reachable", "Make Studio Reachable"]),
    ])
    func closed(origin: Bool, destination: Bool, opens: [String]) {
        let context = context(origin: origin, destination: destination)

        #expect(WorkSuggestionCard.notices(for: card(), in: context).compactMap(\.openTitle) == opens)
        #expect(titles(context) == ["Add and Start Without Messages", "Dismiss"])
        #expect(WorkSuggestionCard.offers(for: card(), in: context).allSatisfy { !$0.isProminent })
        #expect(WorkSuggestionCard.Action.startWithoutMessages.press == .start(.newWorkspace))
        #expect(words(context).contains(
            "Lumen does not accept messages from other profiles, so this chat cannot write to the new workspace."
        ) == !destination)
        #expect(words(context).contains(
            "Studio does not accept messages from other profiles, so replies from the new workspace will not "
                + "come back to this chat."
        ) == !origin)
        #expect(words(context).last == WorkSuggestionWording.startsUnlinked)
    }

    @Test("a chat in a mode that never asks says so and still starts")
    func mode() throws {
        let context = context(obstacle: .mode(.bypassPermissions))
        let last = try #require(words(context).last)

        #expect(titles(context) == ["Add Project and Start", "Dismiss"])
        #expect(last.contains("runs in \(PermissionMode.bypassPermissions.label)"))
        #expect(last.contains("Switch it to \(PermissionMode.acceptEdits.label)"))
        #expect(!words(context).joined().contains(WorkSuggestionWording.bothSidesWrite))
    }

    @Test("an agent that never crosses is named, and an orchestrator is told only the way back is shut")
    func agents() {
        #expect(words(context(obstacle: .agent(.codex))).joined().contains("runs on Codex, which cannot write"))
        #expect(words(context(obstacle: .mode(.bypassPermissions), leads: true)).joined().contains("This chat can still write to it"))
    }

    @Test("a project of another profile is named with that profile and starts there")
    func projectElsewhere() {
        let open = context(project: Self.parser)
        let closed = context(project: Self.parser, destination: false)

        #expect(WorkSuggestionCard.targetLine(for: card(), in: open)
            == "In parser, which is already a project in Lumen. The new workspace starts there and uses the accounts of Lumen.")
        #expect(titles(open) == ["Start in Lumen", "Dismiss"])
        #expect(titles(closed) == ["Start Without Messages", "Dismiss"])
        #expect(WorkSuggestionCard.profileChoices(for: card(), in: open).isEmpty)
        #expect(!WorkSuggestionCard.opensAsDraft(card(.project(Self.parser.id)), in: open))
    }

    @Test("a folder added to the chat's own profile meanwhile is offered as a plain workspace")
    func ownProject() {
        let context = WorkSuggestionCard.Context(
            projectName: "parser", workspaceName: "Importer",
            destination: WorkSuggestionDestination(profile: Self.lumen, project: Self.parser)
        )

        #expect(titles(context) == ["New Workspace", "Dismiss"])
        #expect(WorkSuggestionCard.targetLine(for: card(), in: context) == "In parser")
        #expect(words(context).isEmpty)
    }

    @Test("a card that started in another profile names it")
    func started() {
        let home = Repo(name: "home", path: "/home", profileID: Self.studio.id)
        let here = Workspace(repoID: home.id, name: "Importer", branch: "a", path: "/a", baseBranch: "main")
        let there = Workspace(repoID: Self.parser.id, name: "T", branch: "b", path: "/b", baseBranch: "main")
        let suggestion = WorkSuggestion(
            stored: WorkSuggestionID("x"), workspaceID: here.id, sessionID: SessionID("s"), anchorSeq: nil, title: "T",
            why: "W", prompt: "P", target: .folder("/path/parser"), state: .startedWorkspace(there.id, name: "T"),
            failure: nil, createdAt: Date(), decidedAt: nil
        )
        let context = WorkSuggestionCard.Context.of(
            suggestion, workspaces: [here, there], repos: [home, Self.parser], chatIsSubagent: false,
            profiles: [Self.studio, Self.lumen]
        )

        #expect(WorkSuggestionCard.statusLine(for: suggestion, in: context) == "Started as T in Lumen")
    }
}
