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

    @Test("a folder git could not be run in at all is unreadable, not plain")
    func refusesWhatItCouldNotInspect() async {
        let gone = TestScratch.unique("unifieddev-gone")

        let setup = await Git.ownSetup(of: gone)

        #expect(setup.unreadable.count == 1)
        #expect(setup.refusal(approving: nil) != nil)
    }
}
