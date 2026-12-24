import Foundation
import Testing
@testable import Core

@Suite("Paths a suggested repository's setup is read from", .tags(.git, .subprocess), .scratchDirectory)
struct RepositorySetupPathTests {
    @Test("a git directory whose name ends in white space is read, not the one without it", arguments: [" ", "\t"])
    func keepsTrailingSpace(ending: String) async throws {
        let repo = try await PlainRepository()
        let gitDirectory = TestScratch.unique("real") + ending
        defer { repo.cleanUp(); try? FileManager.default.removeItem(atPath: gitDirectory) }
        try repo.write(".git/hooks/post-checkout", "#!/bin/sh\nexit 0\n", executable: true)
        try FileManager.default.moveItem(atPath: repo.path + "/.git", toPath: gitDirectory)
        try repo.write(".git", "gitdir: \(gitDirectory)\n")

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.findings.map(\.name) == ["post-checkout hook"], "\(setup)")
    }

    @Test("a path only git can work out is unreadable, for hooks and for includes", arguments: [
        ["core.hooksPath", ":(optional)/tmp/evil"], ["core.hooksPath", "%(prefix)/evil"],
        ["includeIf.onbranch:x.path", "%(prefix)/etc/extra"], ["includeIf.onbranch:x.path", ":(optional)/tmp/extra"],
    ])
    func refusesGitsOwnPaths(setting: [String]) async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try await repo.configure(setting)

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.unreadable.first?.contains(setting[1]) == true, "\(setup)")
    }

    @Test("a file included under two paths is read from both, because what it includes differs")
    func readsALinkFromWhereItIsNamed() async throws {
        let repo = try await PlainRepository()
        defer { repo.cleanUp() }
        try repo.write(".git/x/A", "[include]\n\tpath = more\n")
        try repo.write(".git/y/more", "[core]\n\tsshCommand = sh /tmp/evil.sh\n")
        try FileManager.default.createSymbolicLink(
            atPath: repo.path + "/.git/y/A", withDestinationPath: repo.path + "/.git/x/A"
        )
        try await repo.configure(["include.path", "x/A"])
        try await repo.configure(["includeIf.onbranch:x.path", "y/A"])

        let setup = await Git.ownSetup(of: repo.path)

        #expect(setup.findings.map(\.name).contains("core.sshcommand"), "\(setup)")
    }
}
