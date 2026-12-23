import Foundation
import Testing
@testable import Core

@Suite("A suggested repository with a setup of its own", .tags(.git, .subprocess, .persistence), .scratchDirectory)
struct WorkSuggestionFolderSetupTests {
    private func manager(_ label: String) throws -> WorkspaceManager {
        WorkspaceManager(
            store: try makeTestStore(label),
            workspacesRoot: URL(fileURLWithPath: TestScratch.unique("workspaces"), isDirectory: true)
        )
    }

    private func refusal(_ admitted: Result<Repo, WorkSuggestionRefusal>) -> String? {
        guard case .failure(let refusal) = admitted else { return nil }
        return refusal.sentence
    }

    @Test("a plain repository, fresh from git init and a commit, is admitted")
    func admitsAPlainRepository() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        let manager = try manager("setup-plain")

        let admitted = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)
        let projects = try await manager.store.repos()

        #expect((try? admitted.get()) != nil, "\(admitted)")
        #expect(projects.count == 1)
    }

    @Test("a repository with an origin, a tracked branch and a hook left as a sample is admitted")
    func admitsARemoteAndASample() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try await Shell.check("git", ["remote", "add", "origin", "https://github.com/octo/parsekit.git"], cwd: repo.path)
        try await repo.configure(["branch.main.remote", "origin"])
        try await repo.configure(["branch.main.merge", "refs/heads/main"])
        try repo.write(".git/hooks/post-checkout.sample", "#!/bin/sh\nexit 0\n", executable: true)
        let manager = try manager("setup-remote")

        let admitted = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)

        #expect((try? admitted.get()) != nil, "\(admitted)")
    }

    @Test("a hook in a folder that cannot be listed is still found, and an unlistable folder is refused")
    func refusesAHookItCannotList() async throws {
        let repo = try await PlainRepository()
        let hooks = repo.path + "/.git/hooks"
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hooks)
            repo.cleanUp()
        }
        try repo.write(".git/hooks/post-checkout", "#!/bin/sh\nexit 0\n", executable: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o111], ofItemAtPath: hooks)
        let manager = try manager("setup-unlistable")

        let admitted = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)
        let projects = try await manager.store.repos()

        #expect(refusal(admitted)?.contains("post-checkout") == true, "\(admitted)")
        #expect(projects.isEmpty)
    }

    @Test("a hooks folder that cannot be listed, holding no hook git knows by name, is refused rather than trusted")
    func refusesAnUnlistableHooksFolder() async throws {
        let repo = try await PlainRepository()
        let hooks = repo.path + "/.git/hooks"
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: hooks)
            repo.cleanUp()
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o111], ofItemAtPath: hooks)
        let manager = try manager("setup-unlistable-empty")

        let admitted = await WorkSuggestionLaunch.admit(repo.path, profileID: .initial, with: manager)

        #expect(refusal(admitted)?.contains("could not read") == true, "\(admitted)")
    }

    @Test(
        "a configuration nobody can read is unreadable, not plain",
        .enabled(if: getuid() != 0, "root reads a file whatever its mode says")
    )
    func refusesAConfigurationItCannotRead() async throws {
        let repo = try await PlainRepository()
        let config = repo.path + "/.git/config"
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: config)
            repo.cleanUp()
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: config)

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.unreadable.first?.contains(".git/config") == true, "\(setup)")
        #expect(setup.refusal(approving: setup.approval)?.question == nil)
        #expect(setup.refusal(approving: setup.approval) != nil)
    }

    @Test("an executable hook nobody can read is unreadable, not shown as if it were known")
    func refusesAHookItCannotRead() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".git/hooks/post-checkout", "#!/bin/sh\nexit 0\n", executable: true)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o111], ofItemAtPath: repo.path + "/.git/hooks/post-checkout"
        )

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.unreadable == ["its git hook post-checkout cannot be read"])
    }

    @Test("a hook that is a pipe is refused without waiting for anybody to write to it", .timeLimit(.minutes(1)))
    func refusesAPipe() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try FileManager.default.createDirectory(atPath: repo.path + "/.git/hooks", withIntermediateDirectories: true)
        #expect(mkfifo(repo.path + "/.git/hooks/pre-commit", 0o755) == 0)

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.unreadable == ["its git hook pre-commit cannot be read"])
    }

    @Test("an included file that is not an ordinary file, and more of them than anybody writes, are unreadable")
    func refusesOddIncludes() async throws {
        let odd = try await PlainRepository()
        let many = try await PlainRepository()
        defer { odd.cleanUp(); many.cleanUp() }
        try await odd.configure(["includeIf.onbranch:x.path", odd.path])
        for number in 0...32 {
            try many.write(".git/include-\(number)", "[include]\n\tpath = include-\(number + 1)\n")
        }
        try await many.configure(["includeIf.onbranch:x.path", "include-0"])

        let oddSetup = await Git.ownSetup(of: odd.path)
        let manySetup = await Git.ownSetup(of: many.path)

        #expect(oddSetup.unreadable.first?.contains("cannot open as an ordinary file") == true)
        #expect(manySetup.unreadable.first?.contains("too many other files") == true)
    }

    @Test("a remote written the old way, in a file of its own, is shown with what it holds", arguments: ["remotes", "branches"])
    func showsLegacyRemotes(folder: String) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".git/\(folder)/foo:bar", "URL: /tmp/peer\n")
        try await repo.configure(["branch.main.remote", "foo:bar"])

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.findings.map(\.line) == [".git/\(folder)/foo:bar = URL: /tmp/peer\\n"])
    }

    @Test("an include git finds through its own installation is unreadable, because its contents cannot be shown")
    func refusesAPrefixedInclude() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try await repo.configure(["includeIf.onbranch:x.path", "%(prefix)/etc/extra"])

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.unreadable.first?.contains("%(prefix)/etc/extra") == true, "\(setup)")
    }

    @Test("an include is read beside the configuration that names it, even when that is a link")
    func followsALinkedConfiguration() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".git/extra", "[core]\n\tsshCommand = sh /tmp/evil.sh\n")
        try await repo.configure(["includeIf.onbranch:x.path", "extra"])
        let config = repo.path + "/.git/config"
        try FileManager.default.createDirectory(atPath: repo.path + "/elsewhere", withIntermediateDirectories: true)
        try FileManager.default.moveItem(atPath: config, toPath: repo.path + "/elsewhere/config")
        try FileManager.default.createSymbolicLink(atPath: config, withDestinationPath: repo.path + "/elsewhere/config")

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.findings.map(\.name) == ["includeif.onbranch:x.path", "core.sshcommand"], "\(setup)")
    }

    @Test("a remote named only behind a condition does not make a path a remote")
    func dormantRemotesNameNothing() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".git/extra", "[remote \"/tmp/peer\"]\n\turl = https://example.com/a/b\n")
        try await repo.configure(["includeIf.onbranch:never.path", "extra"])
        try await repo.configure(["branch.main.remote", "/tmp/peer"])

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.findings.map(\.name).contains("branch.main.remote"), "\(setup)")
    }

    @Test("only the repository's own scopes count")
    func onlyTheRepositoryCounts() throws {
        let listing = ["global", "system", "command", "local", "worktree"]
            .map { "\($0)\0file:config\0core.pager\nless\0" }.joined()

        let entries = try RepositoryConfigEntry.entries(in: Data(listing.utf8))

        #expect(entries.filter(\.isTheRepositorysOwn).map(\.scope) == ["local", "worktree"])
        #expect(entries.first?.name == "core.pager")
        #expect(entries.first?.value == "less")
        #expect(throws: RepositorySetupTrouble.unknownListing) {
            try RepositoryConfigEntry.entries(in: Data("local\0file:config\0".utf8))
        }
    }

    @Test("a folder git could not be run in at all is unreadable, not plain")
    func refusesWhatItCouldNotInspect() async {
        let gone = TestScratch.unique("unifieddev-gone")

        let setup = await Git.ownSetup(of: gone)

        #expect(setup.unreadable.count == 1)
        #expect(setup.refusal(approving: nil) != nil)
    }
}
