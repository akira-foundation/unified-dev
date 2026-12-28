import Foundation
import Testing
@testable import Core

private let localAgentsEnabled = ProcessInfo.processInfo.environment["UD_LOCAL_AGENTS"] == "1"

@Suite(
    "The alias probe with the installed Claude Code, confined to this Mac and to an invented login",
    .enabled(if: localAgentsEnabled), .tags(.agentProtocol, .subprocess, .security),
    .scratchDirectory, .serialized, .timeLimit(.minutes(5))
)
struct ClaudeAliasProbeRealCLITests {
    private let aliases = ClaudeModelCatalog.builtIn.map(\.id)

    @Test("the model request and the refresh go to the two local addresses, and nothing goes anywhere else", arguments: InventedLogin.allCases)
    func sendsNothingOffTheMachine(login: InventedLogin) async throws {
        let claude = try await ConfinedClaude(login: login)

        let answers = await claude.probe().resolve(aliases, account: claude.account)

        #expect(Set(answers.probed.keys) == Set(aliases))
        #expect(claude.runs.count == aliases.count)
        for run in claude.runs {
            #expect(await run.process.exitStatus != LocalOnlySandbox.killed)
            #expect(run.model.saw("POST /v1/messages"))
            #expect(run.model.exchanges.allSatisfy { $0.outcome?.isStillWaiting == true })
            #expect(run.proxy.exchanges.allSatisfy { $0.outcome?.wasClosedUnanswered == true })
            #expect(run.proxy.saw("CONNECT platform.claude.com:443") == (login == .expired))
        }
    }

    @Test(
        "a directory this version has already used keeps every byte, the login and the refresh lock included",
        arguments: InventedLogin.allCases, [ProbePace.asTheAppRuns, .untilRequestsAreSent]
    )
    func leavesTheAccountAsItWas(login: InventedLogin, pace: ProbePace) async throws {
        let claude = try await ConfinedClaude(login: login, pace: pace)
        let probe = claude.probe()
        for _ in 1...2 { _ = await probe.resolve(["opus"], account: claude.account) }
        let before = try claude.accountFiles()

        let answers = await probe.resolve(aliases, account: claude.account)

        let after = try claude.accountFiles()
        let changed = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
        #expect(Set(answers.probed.keys) == Set(aliases))
        #expect(before[".claude.json"] != nil)
        #expect(before[".credentials.json"] == claude.credentials)
        #expect(after[".credentials.json"] == claude.credentials)
        #expect(!after.keys.contains { $0.hasPrefix(".oauth_refresh.lock") })
        #expect(changed.filter { !"plugins/store/".hasPrefix($0 + "/") && !$0.hasPrefix("plugins/store/") }.isEmpty)
        withKnownIssue("the CLI rewrites a built in plugin's own store when it starts", isIntermittent: true) {
            #expect(changed.isEmpty)
        }
    }

    @Test("the Keychain is only asked to read the entries of the invented directory", arguments: InventedLogin.allCases)
    func neverAsksForTheOwnersLogin(login: InventedLogin) async throws {
        let claude = try await ConfinedClaude(login: login)

        _ = await claude.probe().resolve(["opus"], account: claude.account)

        let requests = claude.keychainRequests
        #expect(!requests.isEmpty)
        for request in requests {
            #expect(request.hasPrefix("find-generic-password "))
            #expect(claude.keychainEntries.contains { request.hasSuffix(" -s " + $0) })
        }
    }

    @Test("a CLI that goes around the proxy is killed before it connects", arguments: InventedLogin.allCases)
    func catchesADirectConnection(login: InventedLogin) async throws {
        let claude = try await ConfinedClaude(login: login, withholdsProxy: true)

        _ = await claude.probe().resolve(["opus"], account: claude.account)

        let run = try #require(claude.runs.first)
        #expect(await run.process.exitStatus == LocalOnlySandbox.killed)
        #expect(!run.process.wasKilledByTheProbe)
        #expect(run.proxy.exchanges.isEmpty)
    }

    @Test("the sandbox kills an address, a name, an unnamed local port, the Keychain tool and launchctl, and lets a named port through")
    func confinementHolds() async throws {
        let directory = TestScratch.unique("sandbox")
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        let sandbox = try LocalOnlySandbox(writable: directory, readable: directory)
        let refusing = try #require(RefusingEndpoint())
        let local = ["/usr/bin/curl", "-s", "-m", "5", refusing.url]
        let refused = [
            ["/usr/bin/curl", "-s", "-m", "5", "http://192.0.2.1"],
            ["/usr/bin/curl", "-s", "-m", "5", "http://nowhere.invalid"],
            local,
            ["/usr/bin/security", "help"],
            ["/bin/launchctl", "version"],
        ]

        for command in refused {
            #expect(try await sandbox.exitStatus(running: command) == LocalOnlySandbox.killed, "\(command)")
        }
        #expect([7, 52, 55, 56].contains(try await sandbox.exitStatus(running: local, reaching: [refusing.port])))
    }
}
