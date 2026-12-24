import Foundation
import Testing
@testable import Core

@Suite("What the setup approval lists", .scratchDirectory)
struct ProjectScriptQuestionTests {
    private let settings = "[scripts]\nsetup = \"./tools/go.sh\"\n"

    private func folder(_ files: [String: String]) throws -> String {
        let root = TestScratch.unique("script-question")
        for (path, contents) in files {
            let full = "\(root)/\(path)"
            try FileManager.default.createDirectory(
                atPath: (full as NSString).deletingLastPathComponent, withIntermediateDirectories: true
            )
            try contents.write(toFile: full, atomically: true, encoding: .utf8)
        }
        return root
    }

    private func question(worktree: String, project: String) throws -> ProjectScriptQuestion {
        let repo = Repo(name: "dockyard", path: project)
        let nothingApproved = FolderApprovalRecord(
            approving: nil,
            of: RepositoryOwnSetup(root: project, findings: [], unreadable: [], fingerprint: "", programs: [], texts: [])
        )
        return try #require(ProjectScriptQuestion(
            .setup, project: repo, worktree: worktree,
            settings: SettingsLoader.load(repo: project, homePaths: []), record: nothingApproved
        ))
    }

    private func script(_ word: String, lines: Int) -> String {
        (1...lines).map { "echo \(word) \($0)" }.joined(separator: "\n") + "\n"
    }

    @Test("a file that is the same in the worktree and the project is listed and counted once")
    func identicalContentOnce() throws {
        let go = script("rig", lines: 35)
        let project = try folder([".unifieddev/settings.toml": settings, "tools/go.sh": go])
        let worktree = try folder(["tools/go.sh": go])

        let question = try question(worktree: worktree, project: project)

        #expect(question.text.components(separatedBy: "file tools/go.sh").count == 2)
        #expect(question.text.components(separatedBy: "echo rig 35").count == 2)
        #expect(question.canBeApproved)
    }

    @Test("two files with one name and different content are both shown and both approved")
    func differentContentTwice() throws {
        let project = try folder([".unifieddev/settings.toml": settings, "tools/go.sh": "echo from the project\n"])
        let worktree = try folder(["tools/go.sh": "echo from the worktree\n"])

        let question = try question(worktree: worktree, project: project)

        #expect(question.text.contains("echo from the project") && question.text.contains("echo from the worktree"))
        #expect(question.items.count == 3)
        #expect(question.canBeApproved)
    }

    @Test("different content still counts twice against what one alert can show")
    func differentContentCountsTwice() throws {
        let project = try folder([".unifieddev/settings.toml": settings, "tools/go.sh": script("project", lines: 35)])
        let worktree = try folder(["tools/go.sh": script("worktree", lines: 35)])

        #expect(try !question(worktree: worktree, project: project).canBeApproved)
    }

    @Test("two names with the same content are both shown")
    func differentNamesTwice() throws {
        let both = "[scripts]\nsetup = \"./tools/go.sh && ./tools/stay.sh\"\n"
        let files = ["tools/go.sh": "true\n", "tools/stay.sh": "true\n"]
        let project = try folder(files.merging([".unifieddev/settings.toml": both]) { one, _ in one })

        let question = try question(worktree: folder(files), project: project)

        #expect(question.text.contains("file tools/go.sh") && question.text.contains("file tools/stay.sh"))
        #expect(question.items.count == 3)
    }

    @Test("a run that found no script file is not a run of the script")
    func missingFileIsNotARun() async throws {
        let fixture = try await SuggestedFolderFixture("missing-script")
        defer { fixture.cleanUp() }
        _ = await fixture.press()
        let project = try #require(try await fixture.project())
        let workspace = try #require(try await fixture.workspace())
        try fixture.repo.write(".unifieddev/settings.toml", "[scripts]\nsetup_file = \"gone.sh\"\n")

        try await fixture.store.update(workspaceID: workspace.id) { $0.apply(.worktreeRebuilt(hasSetupScript: true)) }
        _ = await fixture.manager.runSetup(workspace: workspace, repo: project, port: 0) { _ in }
        var rebuilt = try #require(try await fixture.workspace())
        #expect(rebuilt.setupLog.contains("gone.sh"))
        rebuilt.apply(.worktreeRebuilt(hasSetupScript: true))

        #expect(!SetupRunOffer.hasRunSetup(setupState: rebuilt.setupState, log: rebuilt.setupLog))
    }
}
