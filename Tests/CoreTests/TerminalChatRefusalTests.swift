import Testing
import Foundation
@testable import Core

@Suite("A refused terminal chat shows the refusal in its pane and starts once an account is chosen", .tags(.persistence), .scratchDirectory)
struct TerminalChatRefusalTests {
    private let user = URL(filePath: "/Users/someone")
    private let noAccount = AgentAccountRefusal(provider: .claudeCode, isChoiceLost: false)

    private var mac: [AgentAccountHome] { [.claudeCode, .codex].compactMap { AgentAccountHome.defaultHome(for: $0, home: user) } }

    private func ownProfileWorkspace(_ store: Store) async throws -> (ProfileID, Workspace) {
        let profile = try await store.createProfile(name: "Akira", colour: Accent.all[1], symbol: "star", accounts: .own)
        let site = try await store.upsert(Repo(name: "site", path: TestScratch.unique("repo"), profileID: profile.id))
        let space = try await store.upsert(Workspace(
            repoID: site.id, name: "w", branch: "b", path: TestScratch.unique("worktree"), baseBranch: "main"
        ))
        return (profile.id, space)
    }

    private func account(_ name: String, in profile: ProfileID, store: Store) async throws -> AgentAccountRow {
        let path = TestScratch.unique("accounts") + "/" + name
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let row = AgentAccountRow(id: AgentAccountID(name), provider: .claudeCode, directory: path, profileID: profile)
        try await store.add(row)
        return row
    }

    private func resolution(_ store: Store, for space: Workspace) async throws -> AgentAccountResolution {
        try await AgentAccountResolver.resolve(
            workspaceID: space.id, repoID: space.repoID, store: store, defaults: mac
        )
    }

    @Test("a refused launch shows the refusal in the pane rather than the setup screen")
    func aRefusalReplacesTheSetupScreen() {
        let pane = TerminalChatPane.decide(isPending: true, refusal: noAccount)

        #expect(pane == .refused(TerminalChatRefusal(noAccount)))
    }

    @Test("a refusal is shown even once nothing waits on setup any more")
    func aRefusalOutlivesTheSetup() {
        let pane = TerminalChatPane.decide(isPending: false, refusal: noAccount)

        #expect(pane == .refused(TerminalChatRefusal(noAccount)))
    }

    @Test("a launch still waiting on setup shows the setup screen")
    func aPendingLaunchShowsSetup() {
        #expect(TerminalChatPane.decide(isPending: true, refusal: nil) == .setup)
    }

    @Test("a launch that started shows the terminal")
    func aStartedLaunchShowsTheTerminal() {
        #expect(TerminalChatPane.decide(isPending: false, refusal: nil) == .terminal)
    }

    @Test("the refusal names the agent, says why it did not start and offers to choose an account")
    func theRefusalSaysWhyAndOffersAChoice() {
        let refusal = TerminalChatRefusal(noAccount)

        #expect(refusal.title == "Claude Code did not start")
        #expect(refusal.message == noAccount.beforeStarting)
        #expect(refusal.message.contains("it has no Claude Code account chosen"))
        #expect(TerminalChatRefusal.action == "Choose an account")
    }

    @Test("a refusal for an account that has gone says so")
    func aLostChoiceSaysSo() {
        let refusal = TerminalChatRefusal(AgentAccountRefusal(provider: .codex, isChoiceLost: true))

        #expect(refusal.title == "Codex did not start")
        #expect(refusal.message.contains("the Codex account chosen for it is not available"))
    }

    @Test("nothing relaunches while the project still has no account for the agent")
    func nothingRelaunchesWhileStillRefused() async throws {
        let store = try makeTestStore("refused-cli-still")
        let (_, space) = try await ownProfileWorkspace(store)
        let chat = SessionID("chat")

        let due = TerminalChatRelaunch.due([chat: noAccount], under: try await resolution(store, for: space))

        #expect(due.isEmpty)
    }

    @Test("choosing an account for the project relaunches the refused chat")
    func aProjectChoiceRelaunches() async throws {
        let store = try makeTestStore("refused-cli-project")
        let (profile, space) = try await ownProfileWorkspace(store)
        let client = try await account("client", in: profile, store: store)
        let chat = SessionID("chat")
        try await store.chooseAgentAccount(ChosenAgentAccount(AgentAccountHome(client)), forRepo: space.repoID)

        let due = TerminalChatRelaunch.due([chat: noAccount], under: try await resolution(store, for: space))

        #expect(due == [chat])
    }

    @Test("choosing a default for the profile relaunches the refused chat")
    func aProfileDefaultRelaunches() async throws {
        let store = try makeTestStore("refused-cli-profile")
        let (profile, space) = try await ownProfileWorkspace(store)
        let client = try await account("client", in: profile, store: store)
        let chat = SessionID("chat")
        try await store.chooseAgentAccount(ChosenAgentAccount(AgentAccountHome(client)), forProfile: profile)

        let due = TerminalChatRelaunch.due([chat: noAccount], under: try await resolution(store, for: space))

        #expect(due == [chat])
    }

    @Test("choosing an account for one agent relaunches only the chats refused for that agent")
    func onlyTheChosenAgentRelaunches() async throws {
        let store = try makeTestStore("refused-cli-provider")
        let (profile, space) = try await ownProfileWorkspace(store)
        let client = try await account("client", in: profile, store: store)
        try await store.chooseAgentAccount(ChosenAgentAccount(AgentAccountHome(client)), forRepo: space.repoID)
        let claude = SessionID("b-claude")
        let another = SessionID("a-claude")
        let codex = SessionID("codex")
        let refused = [
            claude: noAccount,
            another: noAccount,
            codex: AgentAccountRefusal(provider: .codex, isChoiceLost: false)
        ]

        let due = TerminalChatRelaunch.due(refused, under: try await resolution(store, for: space))

        #expect(due == [another, claude])
    }
}
