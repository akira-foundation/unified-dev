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
            await GitHubHosts.$sshConfigurationOverride.withValue({ destination in
                let host = destination.split(separator: "@").last.map(String.init) ?? destination
                return ShellResult(
                    status: alias[host] == "" ? 255 : 0,
                    stdout: "user git\nhostname \(alias[host] ?? host)\nport 22\n", stderr: ""
                )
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

    @Test("an alias for Bitbucket, or one ssh cannot follow, is unchecked and never clear", arguments: ["bitbucket.org", ""])
    func aliasNobodyChecks(host: String) async throws {
        #expect(try await check("git@Team:akira/app.git", alias: ["Team": host]) { Self.open } == .unchecked)
    }

    @Test("a Bitbucket remote is unchecked, beside another host or at an address the app does not know")
    func bitbucketRemote() async throws {
        #expect(try await check("ssh://git@altssh.bitbucket.org:443/akira/app.git") { Self.open } == .unchecked)
        #expect(try await check("https://gitlab.com/akira/app.git", gh: { Self.open }) {
            try await $0.git(["remote", "add", "team", "git@bitbucket.org:akira/app.git"])
        } == .unchecked)
    }

    @Test("ssh is asked with the user, the case and the port the remote is written with", arguments: [
        ("git@GHE-Work:akira/app.git", "git@GHE-Work"), ("work:akira/app.git", "work"),
        ("ssh://git@work:2222/akira/app.git", "ssh://git@work:2222"), ("ssh://work/akira/app.git", "work"),
        ("git@[work:2222]:akira/app.git", "ssh://git@work:2222"),
        ("https://gitlab.com/akira/app.git", nil), ("/srv/app.git", nil),
    ])
    func destination(remote: String, expected: String?) {
        #expect(GitHubHosts.sshDestination(of: remote) == expected)
    }

    @Test("ssh itself names the host, and a destination it refuses is an error")
    func realSSH() async throws {
        #expect(try await GitHubHosts.sshHostName(of: "ssh://git@Unified-Dev.invalid:2222") == "unified-dev.invalid")
        await #expect(throws: GitHubError.self) {
            try await GitHubHosts.sshHostName(of: "ssh://git@unified-dev.invalid:port")
        }
    }

    @Test("an account that cannot be read, or a list that cannot, is an error and not an unknown host")
    func unreadable() async throws {
        let fixture = try await OpenPullRequestFixture()
        defer { fixture.cleanUp() }
        let remote = "https://code.acme.com/akira/app.git"
        try await fixture.git(["remote", "set-url", "origin", remote])
        let readable = try #require(try login(hosts: "github.com:\n").directory)
        let broken = URL(filePath: TestScratch.unique("gh"))
        try FileManager.default.createDirectory(at: broken.appending(path: "hosts.yml"), withIntermediateDirectories: true)
        func serves(_ login: GitHubLogin) async throws -> Bool {
            try await GitHub.$login.withValue(login) {
                try await GitHubHosts.serve(anyOf: [remote], in: fixture.repo.path, environment: [:])
            }
        }

        #expect(try await !serves(.profile(ProfileID("tests"), directory: readable)))
        await #expect(throws: GitHubError.self) { try await serves(.unresolved(directory: readable)) }
        await #expect(throws: CocoaError.self) { try await serves(.profile(ProfileID("tests"), directory: broken)) }
    }

    @Test("GH_HOST and an enterprise token name a host gh can answer about", arguments: [
        ["GH_HOST": "Code.acme.com"], ["GH_ENTERPRISE_TOKEN": "token"], ["GITHUB_ENTERPRISE_TOKEN": "token"],
    ])
    func environment(variables: [String: String]) async throws {
        var environment = variables
        environment["GH_CONFIG_DIR"] = TestScratch.unique("gh")
        #expect(try await GitHub.$login.withValue(.thisMac) {
            try await GitHubHosts.serve(
                anyOf: ["https://code.acme.com/akira/app.git"], in: "/", environment: environment
            )
        })
    }

    @Test("every host gh lists is read, however its entry is written")
    func hostsFile() throws {
        let directory = URL(filePath: TestScratch.unique("gh"))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #expect(try GitHubHostsFile.hosts(in: directory).isEmpty)
        try "# mine: yes\ngithub.com:\n    user: a\n'B.acme.com': {user: b, git_protocol: ssh}\nc.acme.com: # see: wiki\n"
            .write(to: directory.appending(path: "hosts.yml"), atomically: true, encoding: .utf8)
        #expect(try GitHubHostsFile.hosts(in: directory) == ["github.com", "b.acme.com", "c.acme.com"])
    }

    @Test("gh's directory follows its own variables")
    func directory() {
        #expect(GitHubHostsFile.directory(environment: ["GH_CONFIG_DIR": "/a", "XDG_CONFIG_HOME": "/b"]).path == "/a")
        #expect(GitHubHostsFile.directory(environment: ["XDG_CONFIG_HOME": "/b"]).path == "/b/gh")
        #expect(GitHubHostsFile.directory(environment: [:]).path.hasSuffix("/.config/gh"))
    }
}
