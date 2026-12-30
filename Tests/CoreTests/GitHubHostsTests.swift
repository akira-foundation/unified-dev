import Foundation
import Testing
@testable import Core

@Suite("Telling a GitHub host from one the app has no service for", .tags(.persistence), .scratchDirectory)
struct GitHubHostsTests {
    private static let signedOut = "To get started with GitHub CLI, please run:  gh auth login"

    private func login(hosts: String?) throws -> GitHubLogin {
        let directory = URL(filePath: TestScratch.unique("gh"))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try hosts?.write(to: directory.appending(path: "hosts.yml"), atomically: true, encoding: .utf8)
        return .profile(ProfileID("tests"), directory: directory)
    }

    private func check(
        _ remote: String, hosts: String? = nil, alias: [String: String] = [:],
        gh: @escaping @Sendable () throws -> ShellResult,
        prepare: (OpenPullRequestFixture) async throws -> Void = { _ in }
    ) async throws -> OpenPullRequestStanding {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        try await fixture.git(["remote", "set-url", "origin", remote])
        try await prepare(fixture)
        return await GitHub.$login.withValue(try login(hosts: hosts)) {
            await GitHubHosts.$sshConfigurationOverride.withValue({ host in
                "user git\nhostname \(alias[host] ?? host)\nport 22\n"
            }) {
                await GitHub.$commandOverride.withValue({ _, _ in try gh() }) {
                    await OpenPullRequestGate.check(fixture.workspace, store: fixture.store, maxAge: .zero)
                }
            }
        }
    }

    private static let open = ShellResult(status: 0, stdout: #"[{"number":1,"headRefName":"fix/1-own"}]"#, stderr: "")

    @Test("a host with no service is clear whatever gh would say, and gh is not asked", arguments: [
        "https://gitlab.com/akira/app.git", "git@gitlab.com:akira/app.git", "ssh://git@git.acme.com:2222/akira/app.git",
        "git@codeberg.org:akira/app.git", "https://bitbucket.acme.com/scm/akira/app.git",
    ])
    func noService(remote: String) async throws {
        let answers: [@Sendable () throws -> ShellResult] = [
            { throw GitHubError("gh: command not found") },
            { ShellResult(status: 4, stdout: "", stderr: Self.signedOut) },
        ]
        for answer in answers {
            #expect(try await check(remote, hosts: "github.com:\n    user: akira\n") {
                Issue.record("gh was asked about a host it has nothing to do with")
                return try answer()
            } == .clear)
        }
    }

    @Test("an enterprise host gh knows is checked, and unchecked when gh cannot answer")
    func enterprise() async throws {
        let hosts = "github.com:\n    user: akira\n\"Code.Acme.com\":\n    users:\n        akira:\n    user: akira\n"
        for remote in ["https://code.acme.com/akira/app.git", "git@code.acme.com:akira/app.git"] {
            #expect(try await check(remote, hosts: hosts) { Self.open } == .open([1]))
            #expect(try await check(remote, hosts: hosts) {
                ShellResult(status: 4, stdout: "", stderr: Self.signedOut)
            } == .unchecked)
        }
    }

    @Test("a host GitHub names stays unchecked while gh is missing or signed out", arguments: [
        "https://github.com/akira/app.git", "git@github.acme.com:akira/app.git", "https://acme.ghe.com/akira/app.git",
    ])
    func namedGitHub(remote: String) async throws {
        #expect(try await check(remote) { throw GitHubError("gh: command not found") } == .unchecked)
        #expect(try await check(remote) { ShellResult(status: 4, stdout: "", stderr: Self.signedOut) } == .unchecked)
    }

    @Test("an ssh alias and an address git rewrites are followed to the host they reach")
    func indirectAddresses() async throws {
        #expect(try await check("git@work:akira/app.git", alias: ["work": "github.com"]) { Self.open } == .open([1]))
        #expect(try await check("git@work:akira/app.git", alias: ["work": "gitlab.com"]) { Self.open } == .clear)
        #expect(try await check("mine:akira/app.git", gh: { Self.open }) {
            try await $0.git(["config", "url.https://github.com/.insteadOf", "mine:"])
        } == .open([1]))
    }

    @Test("the host name is read out of what ssh prints, and nothing else is")
    func sshConfiguration() {
        #expect(GitHubHosts.hostName(inSSHConfiguration: "host work\nuser git\nhostname github.com\n") == "github.com")
        #expect(GitHubHosts.hostName(inSSHConfiguration: "host work\nhostkeyalias github.com\n") == nil)
    }

    @Test("gh's directory follows its own variables")
    func directory() {
        #expect(GitHubHostsFile.directory(environment: ["GH_CONFIG_DIR": "/a", "XDG_CONFIG_HOME": "/b"]).path == "/a")
        #expect(GitHubHostsFile.directory(environment: ["XDG_CONFIG_HOME": "/b"]).path == "/b/gh")
        #expect(GitHubHostsFile.directory(environment: [:]).path.hasSuffix("/.config/gh"))
    }
}
