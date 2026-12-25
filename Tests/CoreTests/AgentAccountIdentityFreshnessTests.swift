import Testing
import Foundation
@testable import Core

@Suite("Agent account identity after a login changes", .scratchDirectory)
struct AgentAccountIdentityFreshnessTests {
    private struct World {
        let home: URL
        let store: Store
        let work: AgentAccountHome

        init() async throws {
            home = URL(filePath: TestScratch.unique("freshness-home"), directoryHint: .isDirectory)
            store = try makeTestStore("identity-freshness")
            work = AgentAccountHome(
                provider: .claudeCode, id: AgentAccountID("work"),
                directory: URL(filePath: TestScratch.unique("freshness-work"), directoryHint: .isDirectory),
                isDefault: false
            )
            for directory in [work.directory] + SpendAccounts.defaultHomes(home: home).map(\.directory) {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try await store.add(AgentAccountRow(
                id: work.id, provider: work.provider, directory: work.directory.path, label: "Work"
            ))
        }

        var defaults: [AgentAccountHome] { SpendAccounts.defaultHomes(home: home) }

        func account(_ subject: Subject) throws -> AgentAccountHome {
            switch subject {
            case .created: work
            case .defaultClaude: try #require(defaults.first { $0.provider == .claudeCode })
            case .defaultCodex: try #require(defaults.first { $0.provider == .codex })
            }
        }

        func signIn(_ account: AgentAccountHome, as email: String) throws {
            try Self.login(email, for: account.provider).write(to: account.identityPath, options: .atomic)
        }

        func signOut(_ account: AgentAccountHome) throws {
            try FileManager.default.removeItem(at: account.identityPath)
        }

        func emails(of account: AgentAccountHome) async throws -> [String?] {
            let resolution = try await AgentAccountResolver.resolve(
                workspaceID: nil, repoID: nil, store: store, defaults: defaults
            )
            let roster = try await SpendRoster.read(store: store, defaults: defaults)
            let listed = await AgentAccountInventory.standingsWithoutAsking(
                rows: try await store.agentAccounts(), defaults: defaults
            )
            return [
                resolution.standings.first { $0.home.id == account.id }?.identity.email,
                roster.identities[account.id]?.email,
                listed.first { $0.home.id == account.id }?.identity.email,
            ]
        }

        private static func login(_ email: String, for provider: AgentKind) -> Data {
            guard provider == .codex else {
                return Data(#"{"oauthAccount":{"emailAddress":"\#(email)"}}"#.utf8)
            }
            let token = [#"{"alg":"none"}"#, #"{"email":"\#(email)"}"#, "signature"]
                .map { Data($0.utf8).base64EncodedString()
                    .replacingOccurrences(of: "+", with: "-")
                    .replacingOccurrences(of: "/", with: "_")
                    .replacingOccurrences(of: "=", with: "") }
                .joined(separator: ".")
            return Data(#"{"tokens":{"id_token":"\#(token)"}}"#.utf8)
        }
    }

    enum Subject: CaseIterable {
        case created
        case defaultClaude
        case defaultCodex
    }

    @Test(arguments: Subject.allCases)
    func aLoginIsShownOnTheNextRead(_ subject: Subject) async throws {
        let world = try await World()
        let account = try world.account(subject)
        #expect(try await world.emails(of: account) == [nil, nil, nil])

        try world.signIn(account, as: "ada@first.example")

        #expect(try await world.emails(of: account) == Array(repeating: "ada@first.example", count: 3))
    }

    @Test(arguments: Subject.allCases)
    func aLogoutLeavesNoIdentityBehind(_ subject: Subject) async throws {
        let world = try await World()
        let account = try world.account(subject)
        try world.signIn(account, as: "ada@first.example")
        #expect(try await world.emails(of: account) == Array(repeating: "ada@first.example", count: 3))

        try world.signOut(account)

        #expect(try await world.emails(of: account) == [nil, nil, nil])
    }

    @Test(arguments: Subject.allCases)
    func aLoginAsSomeoneElseInTheSameFolderReplacesTheIdentity(_ subject: Subject) async throws {
        let world = try await World()
        let account = try world.account(subject)
        try world.signIn(account, as: "ada@first.example")
        #expect(try await world.emails(of: account) == Array(repeating: "ada@first.example", count: 3))

        try world.signIn(account, as: "bea@other.example")

        #expect(try await world.emails(of: account) == Array(repeating: "bea@other.example", count: 3))
    }

    @Test func movingAProjectToAnotherAccountShowsThatAccountsIdentity() async throws {
        let world = try await World()
        let own = try world.account(.defaultClaude)
        try world.signIn(own, as: "ada@home.example")
        try world.signIn(world.work, as: "ada@work.example")
        let repo = try await world.store.upsert(Repo(name: "atlas", path: "/tmp/atlas"))

        #expect(try await launched(in: repo, world: world) == "ada@home.example")
        try await world.store.chooseAgentAccount(ChosenAgentAccount(world.work), forRepo: repo.id)
        #expect(try await launched(in: repo, world: world) == "ada@work.example")
        try await world.store.chooseAgentAccount(ChosenAgentAccount(inheritedBy: .claudeCode), forRepo: repo.id)
        #expect(try await launched(in: repo, world: world) == "ada@home.example")
    }

    private func launched(in repo: Repo, world: World) async throws -> String? {
        let resolution = try await AgentAccountResolver.resolve(
            workspaceID: nil, repoID: repo.id, store: world.store, defaults: world.defaults
        )
        let home = try #require(resolution.home(for: .claudeCode))
        return resolution.standings.first { $0.home.id == home.id }?.identity.email
    }
}
