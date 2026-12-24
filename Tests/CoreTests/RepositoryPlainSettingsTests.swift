import Foundation
import Testing
@testable import Core

@Suite("Settings a suggested repository may carry without a question", .tags(.git, .subprocess, .persistence), .scratchDirectory)
struct RepositoryPlainSettingsTests {
    private func manager(_ label: String) throws -> WorkspaceManager {
        WorkspaceManager(
            store: try makeTestStore(label),
            workspacesRoot: URL(fileURLWithPath: TestScratch.unique("workspaces"), isDirectory: true)
        )
    }

    @Test("a repository in everyday use, with what git, gh and Unified Dev write, is admitted")
    func admitsEverydayUse() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        for setting in [
            ["core.untrackedCache", "true"],
            ["core.fsmonitor", "true"],
            ["feature.manyFiles", "true"],
            ["remote.origin.url", "https://github.com/octo/parsekit.git"],
            ["remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*"],
            ["remote.origin.gh-resolved", "base"],
            ["branch.main.remote", "origin"],
            ["branch.main.merge", "refs/heads/main"],
            ["branch.main.gh-merge-base", "develop"],
            ["branch.main.unifieddev-base-remote", "origin"],
        ] {
            try await repo.configure(setting)
        }
        let manager = try manager("plain-everyday")

        let admitted = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)
        let projects = try await manager.store.repos()

        #expect((try? admitted.get()) != nil, "\(admitted)")
        #expect(projects.count == 1)
    }

    @Test("a setting that cannot run anything is covered", arguments: [
        ("core.untrackedcache", "keep"), ("core.fsmonitor", "true"), ("core.fsmonitor", "false"),
        ("core.fsmonitor", "ON"), ("feature.manyfiles", "true"), ("index.version", "4"), ("index.skiphash", "true"),
        ("remote.up.stream.url", "git@github.com:octo/parsekit.git"),
        ("remote.origin.pushurl", "ssh://git@github.com/octo/parsekit.git"),
        ("branch.feat/x.remote", "."), ("branch.feat/x.pushremote", "https://github.com/fork/parsekit.git"),
        ("branch.feat/x.merge", "refs/heads/feat/x"), ("branch.feat/x.gh-merge-base", "develop"),
        ("extensions.refstorage", "reftable"),
    ])
    func covers(name: String, value: String) {
        let entry = RepositoryConfigEntry(name: name, value: value)

        #expect(RepositoryPlainSettings(among: [entry]).covers(entry))
    }

    @Test("a remote is covered by name only when the repository names it with an address")
    func remotesByName() {
        let url = RepositoryConfigEntry(name: "remote.origin.url", value: "https://github.com/octo/parsekit.git")
        let settings = RepositoryPlainSettings(among: [url])

        #expect(settings.covers(RepositoryConfigEntry(name: "branch.x.unifieddev-base-remote", value: "origin")))
        #expect(settings.covers(RepositoryConfigEntry(name: "branch.x.remote", value: "origin")))
        #expect(!settings.covers(RepositoryConfigEntry(name: "branch.x.remote", value: "evil")))
        #expect(!settings.covers(RepositoryConfigEntry(name: "branch.x.unifieddev-base-remote", value: "--upload-pack=evil")))
    }

    @Test("a remote's name is compared byte by byte, the way git compares it")
    func remotesByBytes() {
        let composed = RepositoryConfigEntry(name: "remote.caf\u{E9}.url", value: "https://github.com/octo/parsekit.git")
        let settings = RepositoryPlainSettings(among: [composed])

        #expect(settings.covers(RepositoryConfigEntry(name: "branch.x.remote", value: "caf\u{E9}")))
        #expect(!settings.covers(RepositoryConfigEntry(name: "branch.x.remote", value: "cafe\u{301}")))
    }

    @Test("bytes that are not text are refused in the repository's settings and ignored in the owner's")
    func bytesThatAreNotText() throws {
        let record = Data("remote.a".utf8) + [0xFF] + Data(".url\nhttps://github.com/octo/parsekit.git\0".utf8)

        #expect(throws: RepositorySetupTrouble.unknownListing) {
            try RepositoryConfigEntry.entries(in: Data("local\0file:.git/config\0".utf8) + record)
        }
        #expect(try RepositoryConfigEntry.entries(in: Data("global\0file:config\0".utf8) + record).count == 1)
    }

    @Test("a value or a name that can reach a program is not covered", arguments: [
        ("core.fsmonitor", "/tmp/watch.sh"), ("core.fsmonitor", "true "), ("core.fsmonitor", "2"),
        ("remote.origin.url", "ext::sh -c evil"), ("remote.origin.url", "evil::address"),
        ("remote.origin.url", "evil://address"), ("remote.origin.url", "file:///tmp/evil"),
        ("remote.origin.url", "/tmp/evil"), ("remote.origin.url", "../evil"),
        ("remote.origin.url", "ssh://-oProxyCommand=evil/x"), ("remote.origin.url", "ssh://git@-oProxyCommand=evil/x"),
        ("remote.origin.url", "-oProxyCommand=evil:x"), ("remote.origin.url", ""),
        ("branch.main.pushremote", "/tmp/evil"), ("branch.main.remote", "ext::sh -c evil"),
        ("remote.--upload-pack=evil.url", "https://github.com/octo/parsekit.git"),
        ("remote.origin.vcs", "evil"), ("remote.origin.receivepack", "evil"),
        ("extensions.refstorage", "evil:///tmp"), ("core.worktree", "/tmp/elsewhere"),
        ("submodule.vendor.url", "https://github.com/octo/vendor.git"),
        ("core.url", "x"), ("user.origin.name", "x"), ("hook.build.command", "evil"),
    ])
    func doesNotCover(name: String, value: String) {
        let entry = RepositoryConfigEntry(name: name, value: value)

        #expect(!RepositoryPlainSettings(among: [entry]).covers(entry))
    }

    @Test("a setting with no value reads as true, the way git reads it")
    func valueless() {
        #expect(RepositoryPlainSettings(among: []).covers(RepositoryConfigEntry(name: "core.fsmonitor", value: nil)))
        #expect(!RepositoryPlainSettings(among: []).covers(RepositoryConfigEntry(name: "remote.origin.url", value: nil)))
    }
}
