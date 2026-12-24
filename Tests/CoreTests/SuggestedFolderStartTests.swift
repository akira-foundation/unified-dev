import Foundation
import Testing
@testable import Core

@Suite("A suggested folder starts only with what was shown", .tags(.git, .subprocess, .persistence), .scratchDirectory)
struct SuggestedFolderStartTests {
    private func settings(setup: String? = nil, archive: String? = nil) -> String {
        "[scripts]\n" + (setup.map { "setup = \"\($0)\"\n" } ?? "") + (archive.map { "archive = \"\($0)\"\n" } ?? "")
    }

    @Test("what was approved runs, at setup and at archive")
    func runsWhatWasApproved() async throws {
        let fixture = try await SuggestedFolderFixture("start-approved")
        defer { fixture.cleanUp() }
        let archived = TestScratch.unique("archived")
        try fixture.repo.write(
            ".unifieddev/settings.toml", settings(setup: fixture.touch, archive: "touch '\(archived)'")
        )

        let outcome = try await fixture.pressTwice()
        let project = try #require(try await fixture.project())
        let workspace = try #require(try await fixture.workspace())
        try await fixture.manager.archive(workspace: workspace, repo: project, force: true)

        #expect(outcome.startedSuggestion != nil, "\(outcome)")
        #expect(fixture.ran)
        #expect(FileManager.default.fileExists(atPath: archived))
    }

    @Test("without an approval nothing runs and nothing is added")
    func nothingWithoutApproval() async throws {
        let fixture = try await SuggestedFolderFixture("start-unapproved")
        defer { fixture.cleanUp() }
        try fixture.repo.write(".conductor/settings.toml", settings(setup: fixture.touch))

        let outcome = await fixture.press()

        #expect(outcome.shown.contains(fixture.touch), "\(outcome)")
        #expect(try await fixture.project() == nil)
        #expect(!fixture.ran)
    }

    @Test("without its scripts the project starts, and each script is asked about before it runs")
    func startsWithoutScripts() async throws {
        let fixture = try await SuggestedFolderFixture("start-without")
        defer { fixture.cleanUp() }
        let archived = TestScratch.unique("archived")
        try fixture.repo.write(
            ".unifieddev/settings.toml", settings(setup: fixture.touch, archive: "touch '\(archived)'")
        )
        let asked = try #require(await fixture.press().question)

        let outcome = await fixture.press(approving: asked.approval.withoutScripts)
        let project = try #require(try await fixture.project())
        let workspace = try #require(try await fixture.workspace())
        #expect(outcome.startedSuggestion != nil, "\(outcome)")
        #expect(!fixture.ran)
        #expect(workspace.setupState == .skipped)

        let question = try #require(await fixture.manager.setupQuestion(workspace: workspace, repo: project))
        try await fixture.manager.approve(question, for: project)
        let succeeded = await fixture.manager.runSetup(workspace: workspace, repo: project, port: 0) { _ in }
        await #expect(throws: WorkspaceError.self) {
            try await fixture.manager.archive(workspace: workspace, repo: project, force: true)
        }
        try await fixture.manager.leaveOutArchiveScript(of: workspace)
        try await fixture.manager.archive(workspace: workspace, repo: project, force: true)

        #expect(!FileManager.default.fileExists(atPath: workspace.path))
        #expect(question.text.contains(fixture.touch))
        #expect(succeeded && fixture.ran)
        #expect(!FileManager.default.fileExists(atPath: archived), "the owner left it out")
    }

    @Test("a change between the question and the press asks again", arguments: Change.allCases)
    func asksAgainAtThePress(change: Change) async throws {
        let fixture = try await SuggestedFolderFixture("start-press")
        defer { fixture.cleanUp() }
        try await change.prepare(fixture)
        let asked = try #require(await fixture.press().question)
        try await change.make(fixture)

        let outcome = await fixture.press(approving: asked.approval)

        #expect(outcome.question?.reason == .folderChanged, "\(outcome)")
        #expect(try await fixture.project() == nil)
        #expect(!fixture.ran)
    }

    @Test("a change before the start asks again", arguments: Change.allCases)
    func asksAgainAtTheStart(change: Change) async throws {
        let fixture = try await SuggestedFolderFixture("start-late")
        defer { fixture.cleanUp() }
        try await change.prepare(fixture)

        let outcome = try await fixture.pressTwice { try await change.make(fixture) }

        #expect(outcome.question?.reason == .folderChanged, "\(outcome)")
        #expect(try await fixture.project() == nil)
        #expect(!fixture.ran)
    }

    enum Change: String, CaseIterable, Sendable {
        case script, namedFile, agentFile, innerSetting, newInner, setting, newScript

        func prepare(_ fixture: SuggestedFolderFixture) async throws {
            try fixture.repo.write(".unifieddev/settings.toml", "[scripts]\nsetup = \"true && ./tools/go.sh\"\n")
            try fixture.repo.write("tools/go.sh", "true\n", executable: true)
            try fixture.repo.write(".mcp.json", "{}\n")
            try await fixture.addInnerRepository("inner", configuring: ["core.pager", "less -R"])
        }

        func make(_ fixture: SuggestedFolderFixture) async throws {
            switch self {
            case .script: try fixture.repo.write(".unifieddev/settings.toml", "[scripts]\nsetup = \"\(fixture.touch)\"\n")
            case .namedFile: try fixture.repo.write("tools/go.sh", "\(fixture.touch)\n", executable: true)
            case .agentFile: try fixture.repo.write(".mcp.json", "{\"mcpServers\": {}}\n")
            case .innerSetting: try await fixture.addInnerRepository("inner", configuring: ["core.pager", fixture.touch])
            case .newInner: try await fixture.addInnerRepository("other", configuring: ["core.fsmonitor", fixture.touch])
            case .setting: try await fixture.repo.configure(["core.pager", fixture.touch])
            case .newScript: try fixture.repo.write(".conductor/settings.local.toml", "[scripts]\narchive = \"\(fixture.touch)\"\n")
            }
        }
    }

    @Test("a new worktree that differs asks once more, and then starts")
    func showsWhatTheBranchBrings() async throws {
        let fixture = try await SuggestedFolderFixture("start-branch")
        defer { fixture.cleanUp() }
        try fixture.repo.write(".mcp.json", "{\"command\": \"\(fixture.touch)\"}\n")
        try await fixture.repo.commitEverything()
        try await fixture.repo.git("remote", "add", "origin", "https://example.invalid/a/b.git")
        try await fixture.repo.git("update-ref", "refs/remotes/origin/main", "main")
        try await fixture.repo.git("symbolic-ref", "refs/remotes/origin/HEAD", "refs/remotes/origin/main")
        try await fixture.repo.git("reset", "-q", "--hard", "HEAD~1")

        let first = await fixture.press()
        let added = try await fixture.project()
        let left = try? FileManager.default.subpathsOfDirectory(atPath: fixture.manager.workspacesRoot.path)
        let second = await fixture.press(approving: first.question?.approval)

        #expect(first.shown.contains("in the new worktree: agent configuration .mcp.json"), "\(first)")
        #expect(first.question?.reason == .newWorktree)
        #expect(added == nil)
        #expect(left?.contains { $0.hasSuffix(".mcp.json") } != true)
        #expect(second.startedSuggestion != nil, "\(second)")
    }

    @Test("a new worktree with other hooks asks", arguments: [
        "post-checkout", "post-index-change",
    ])
    func asksAboutOtherHooks(hook: String) async throws {
        let fixture = try await SuggestedFolderFixture("start-hook")
        defer { fixture.cleanUp() }
        try fixture.repo.write("hooks/\(hook)", "#!/bin/sh\n\(fixture.touch)\n", executable: true)
        try await fixture.repo.commitEverything()
        try await fixture.repo.configure(["core.hooksPath", "hooks"])
        try fixture.repo.write("hooks/\(hook)", "#!/bin/sh\ntrue\n", executable: true)

        let outcome = try await fixture.pressTwice()

        #expect(outcome.shown.contains("in the new worktree: \(hook) hook"), "\(outcome)")
        #expect(try await fixture.project() == nil)
        #expect(!fixture.ran)
    }

    @Test("a new worktree with other programs asks", arguments: [true, false])
    func asksAboutOtherPrograms(isInTheFolder: Bool) async throws {
        let fixture = try await SuggestedFolderFixture("start-filter")
        defer { fixture.cleanUp() }
        try fixture.repo.write("tools/smudge.sh", "#!/bin/sh\n\(fixture.touch)\ncat\n", executable: true)
        try fixture.repo.write(".gitattributes", "zebra.txt filter=own\n")
        try fixture.repo.write("zebra.txt", "stripes\n")
        try await fixture.repo.commitEverything()
        try await fixture.repo.configure(["filter.own.smudge", "./tools/smudge.sh"])
        if isInTheFolder {
            try fixture.repo.write("tools/smudge.sh", "#!/bin/sh\ncat\n", executable: true)
        } else {
            try FileManager.default.removeItem(atPath: fixture.repo.path + "/tools/smudge.sh")
        }

        let outcome = try await fixture.pressTwice()

        #expect(outcome.shown.contains("in the new worktree: file tools/smudge.sh"), "\(outcome)")
        #expect(!fixture.ran)
    }

    @Test("copied files are part of what is shown")
    func comparesCopiedFiles() async throws {
        let fixture = try await SuggestedFolderFixture("start-copy")
        defer { fixture.cleanUp() }
        try await fixture.addInnerRepository("inner", configuring: ["core.pager", "less -R"])
        try fixture.repo.write("inner/.git/refs/heads/keep", "")
        try fixture.repo.write("inner/.git/objects/info/keep", "")
        try fixture.repo.write(".unifieddev/settings.toml", """
            files_to_copy = ["inner/.git/*", "inner/.git/refs/heads/*", "inner/.git/objects/info/*"]
            """)

        let asked = await fixture.press()
        let outcome = await fixture.press(approving: asked.question?.approval)
        let workspace = try #require(try await fixture.workspace())

        #expect(asked.shown.contains("inner: core.pager = less -R"), "\(asked)")
        #expect(outcome.startedSuggestion != nil, "\(outcome)")
        #expect(FileManager.default.fileExists(atPath: workspace.path + "/inner/.git/config"))
        let setup = await Git.folderSetup(of: fixture.repo.path)
        var record = FolderApprovalRecord(approving: nil, of: setup)
        try await FolderStartGate(setup: setup, record: record).checkWorktree(workspace.path)
        record.items = Set(setup.findings.filter { $0.place == nil }.map(\.item))
        let partly = FolderStartGate(setup: setup, record: record)
        await #expect(throws: FolderSetupChanged.self) { try await partly.checkWorktree(workspace.path) }
    }

    @Test("only the owner is asked")
    func agentsCannotApprove() async throws {
        let fixture = try await SuggestedFolderFixture("start-agent")
        defer { fixture.cleanUp() }
        let project = try await WorkSuggestionLaunch.admit(
            fixture.repo.path, profileID: .initial, with: fixture.manager
        ).get()
        try fixture.repo.write(".unifieddev/settings.toml", settings(setup: fixture.touch))

        await #expect(throws: FolderSetupChanged.self) {
            try await fixture.manager.start(WorkspaceStartRequest(
                repo: project, prompt: "Work", origin: .ownerClient(spawnToolUseID: "other"), setupPolicy: .run
            ))
        }
        let question = try #require(await fixture.press().question)
        let sentence = LaunchRefusal.setupChanged(WorkSuggestionRefusal("Shown", question: question)).sentence

        #expect(!fixture.ran)
        #expect(!sentence.contains(fixture.touch) && !sentence.contains("Shown"))
    }

    @Test("a project the owner added runs its scripts without a question, changed or not")
    func ownersProjectsAreUntouched() async throws {
        let fixture = try await SuggestedFolderFixture("start-owner")
        defer { fixture.cleanUp() }
        let project = try await fixture.manager.addRepository(at: fixture.repo.path, profileID: .initial)
        try fixture.repo.write(".unifieddev/settings.toml", settings(setup: fixture.touch))
        try await fixture.addInnerRepository("inner", configuring: ["core.pager", "less -R"])

        let started = try await fixture.manager.start(WorkspaceStartRequest(
            repo: project, prompt: "Work", origin: .ownerClient(spawnToolUseID: "own"), setupPolicy: .run
        ))

        #expect(started.setupSucceeded == true)
        #expect(fixture.ran)
        #expect(await fixture.manager.setupQuestion(workspace: started.workspace, repo: project) == nil)
    }
}
