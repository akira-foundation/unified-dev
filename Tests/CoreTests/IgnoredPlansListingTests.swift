import Foundation
import Testing
@testable import Core

@Suite("Listing the ignored plans on their own", .tags(.git, .destructive), .scratchDirectory)
struct IgnoredPlansListingTests {
    private static let plan = "docs/superpowers/plans/canvas.md"

    private func makeWorktree(ignoring: String) async throws -> TempRepo {
        let worktree = try await TempRepo()
        try await Shell.check("git", ["config", "core.excludesFile", "/dev/null"], cwd: worktree.path)
        try worktree.write(".gitignore", ignoring)
        try await worktree.commit("ignore the documents")
        return worktree
    }

    private func plansAmongAllIgnoredWork(_ worktree: TempRepo) async throws -> [String] {
        try await Git.ignoredWork(worktree: worktree.path).filter { $0.hasPrefix(AgentPlans.folder) }.sorted()
    }

    @Test(
        "the plans are the same ones the whole listing finds, whatever the project ignores",
        arguments: [
            ("docs/\n", [plan, "docs/superpowers/specs/build/[draft].md"]),
            ("docs/superpowers/\n", [plan, "docs/superpowers/specs/build/[draft].md"]),
            ("docs/superpowers/plans/\n", [plan]),
            ("*.log\n", []),
        ]
    )
    func samePlans(ignoring: String, expected: [String]) async throws {
        let worktree = try await makeWorktree(ignoring: ignoring)
        defer { worktree.cleanUp() }
        try worktree.write(Self.plan, "the plan\n")
        try worktree.write("docs/superpowers/specs/build/[draft].md", "the spec\n")
        try worktree.write("docs/api/index.html", "generated\n")
        try worktree.write("docs/superpowers-notes.md", "beside the folder\n")

        let plans = try await Git.ignoredPlans(worktree: worktree.path).sorted()

        #expect(plans == expected.sorted())
        #expect(try await plansAmongAllIgnoredWork(worktree) == plans)
    }

    @Test("repositories in and around the plans are listed as the whole listing has them",
          arguments: ["docs", "docs/superpowers", "docs/superpowers/plans", "docs/superpowers/reference"])
    func nestedRepository(at folder: String) async throws {
        let worktree = try await makeWorktree(ignoring: "docs/\n")
        defer { worktree.cleanUp() }
        try worktree.write(Self.plan, "the plan\n")
        try worktree.write("\(folder)/notes.md", "notes\n")
        try await Shell.check(
            "git", ["init", "-q", (worktree.path as NSString).appendingPathComponent(folder)]
        )

        let plans = try await Git.ignoredPlans(worktree: worktree.path).sorted()

        #expect(try await plansAmongAllIgnoredWork(worktree) == plans)
    }

    @Test("a worktree with no plans, or a link where the folder would be, lists none", arguments: [false, true])
    func noPlans(isLinked: Bool) async throws {
        let worktree = try await makeWorktree(ignoring: "docs/\n")
        defer { worktree.cleanUp() }
        try worktree.write("docs/api/index.html", "generated\n")
        if isLinked {
            try FileManager.default.createSymbolicLink(
                atPath: (worktree.path as NSString).appendingPathComponent("docs/superpowers"),
                withDestinationPath: "api"
            )
        }

        #expect(try await Git.ignoredPlans(worktree: worktree.path).isEmpty)
        #expect(try await plansAmongAllIgnoredWork(worktree).isEmpty)
    }

    @Test("a folder git cannot answer for throws rather than listing no plans")
    func unanswerableFolderThrows() async throws {
        let folder = TestScratch.unique("not-a-repository")
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }

        await #expect(throws: ShellError.self) {
            try await Git.ignoredPlans(worktree: folder)
        }
    }

    @Test("two files differ by presence, by size and by content, and a link by its own size")
    func fileComparison() throws {
        let folder = TestScratch.unique("file-comparison")
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }
        func path(_ name: String) -> String { (folder as NSString).appendingPathComponent(name) }
        for (name, content) in [("one", "same"), ("two", "same"), ("other", "else"), ("longer", "same and more")] {
            try content.write(toFile: path(name), atomically: true, encoding: .utf8)
        }
        try FileManager.default.createSymbolicLink(atPath: path("link"), withDestinationPath: path("one"))
        try FileManager.default.createSymbolicLink(atPath: path("dangling"), withDestinationPath: path("missing"))

        try "same".write(toFile: path("locked"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: path("locked"))

        #expect(Git.fileDiffers(path("one"), path("locked")))
        #expect(Git.fileDiffers(path("locked"), path("one")))
        #expect(!Git.fileDiffers(path("one"), path("two")))
        #expect(Git.fileDiffers(path("one"), path("other")))
        #expect(Git.fileDiffers(path("one"), path("longer")))
        #expect(Git.fileDiffers(path("one"), path("missing")))
        #expect(!Git.fileDiffers(path("missing"), path("one")))
        #expect(Git.fileDiffers(path("link"), path("one")))
        #expect(!Git.fileDiffers(path("dangling"), path("one")))
        #expect(Git.fileDiffers(path("one"), path("dangling")))
    }
}
