import Foundation
import os
import Testing
@testable import Core

@Suite("What a suggested folder can run is compared again", .tags(.git, .subprocess, .persistence), .scratchDirectory)
struct SuggestedFolderComparisonTests {
    private func settings(setup: String? = nil, archive: String? = nil) -> String {
        "[scripts]\n" + (setup.map { "setup = \"\($0)\"\n" } ?? "") + (archive.map { "archive = \"\($0)\"\n" } ?? "")
    }

    @Test("a setup script that changes later waits for the owner, and so does an archive script")
    func laterChangesWait() async throws {
        let fixture = try await SuggestedFolderFixture("start-later")
        defer { fixture.cleanUp() }
        _ = await fixture.press()
        let project = try #require(try await fixture.project())
        let workspace = try #require(try await fixture.workspace())
        try fixture.repo.write(".unifieddev/settings.toml", settings(setup: fixture.touch, archive: fixture.touch))

        let succeeded = await fixture.manager.runSetup(workspace: workspace, repo: project, port: 0) { _ in }
        let error = await #expect(throws: WorkspaceError.self) {
            try await fixture.manager.archive(workspace: workspace, repo: project, force: true)
        }

        #expect(!succeeded && !fixture.ran)
        #expect(await fixture.manager.setupQuestion(workspace: workspace, repo: project)?.text.contains(fixture.touch) == true)
        guard case .archiveScriptNeedsApproval(let question)? = error else { return #expect(Bool(false), "\(error as Any)") }
        #expect(FileManager.default.fileExists(atPath: workspace.path))

        try await fixture.manager.approve(question, for: project)
        try await fixture.manager.archive(workspace: workspace, repo: project, force: true)
        #expect(fixture.ran)
    }

    @Test("a file in the worktree that the setup script names is compared with the one shown")
    func worktreeFilesAreCompared() async throws {
        let fixture = try await SuggestedFolderFixture("start-worktree-file")
        defer { fixture.cleanUp() }
        try fixture.repo.write("tools/go.sh", "true\n", executable: true)
        try fixture.repo.write(".unifieddev/settings.toml", settings(setup: "./tools/go.sh"))
        try await fixture.repo.commitEverything()
        let outcome = try await fixture.pressTwice()
        let project = try #require(try await fixture.project())
        let workspace = try #require(try await fixture.workspace())
        try "\(fixture.touch)\n".write(toFile: workspace.path + "/tools/go.sh", atomically: false, encoding: .utf8)

        let succeeded = await fixture.manager.runSetup(workspace: workspace, repo: project, port: 0) { _ in }

        #expect(outcome.startedSuggestion != nil, "\(outcome)")
        #expect(!succeeded && !fixture.ran)
    }

    @Test("a file a hook runs is shown, and compared like the hook", arguments: [
        "hooks/_/h", "hooks/post-checkout", "tools/more.sh", ".git/hooks/lib",
    ])
    func hookFilesAreCompared(file: String) async throws {
        let fixture = try await SuggestedFolderFixture("start-hook-file")
        defer { fixture.cleanUp() }
        try fixture.repo.write("hooks/_/post-checkout", "#!/bin/sh\n./tools/more.sh\n", executable: true)
        for path in ["hooks/_/h", "hooks/post-checkout"] { try fixture.repo.write(path, "true\n") }
        try fixture.repo.write("tools/more.sh", "true\n", executable: true)
        try fixture.repo.write(".git/hooks/pre-push", "#!/bin/sh\n", executable: true)
        try fixture.repo.write(".git/hooks/lib", "true\n")
        try await fixture.repo.configure(["core.hooksPath", "hooks/_"])

        let asked = await fixture.press()
        try fixture.repo.write(file, "\(fixture.touch)\n", executable: true)
        let outcome = await fixture.press(approving: asked.question?.approval)

        #expect(asked.shown.contains("file \(file):\n    true"), "\(asked)")
        #expect(outcome.question?.reason == .folderChanged, "\(outcome)")
        #expect(!fixture.ran)
    }

    @Test("an approved checkout hook runs in the new worktree")
    func approvedHooksRun() async throws {
        let fixture = try await SuggestedFolderFixture("start-hook-runs")
        defer { fixture.cleanUp() }
        try fixture.repo.write(".git/hooks/post-checkout", "#!/bin/sh\ntest $3 = 1 && \(fixture.touch)\n", executable: true)
        try fixture.repo.write(".git/hooks/post-index-change", "#!/bin/sh\ntrue\n", executable: true)

        let asked = await fixture.press()
        let outcome = await fixture.press(approving: asked.question?.approval)

        #expect(asked.shown.contains(fixture.touch))
        #expect(outcome.startedSuggestion != nil, "\(outcome)")
        #expect(fixture.ran)
    }

    @Test("an included setting is part of the comparison")
    func comparesHooksOfTheWorktree() async throws {
        let fixture = try await SuggestedFolderFixture("start-hook-include")
        defer { fixture.cleanUp() }
        try fixture.repo.write("own/post-index-change", "#!/bin/sh\n\(fixture.touch)\n", executable: true)
        try await fixture.repo.commitEverything()
        try fixture.repo.write("own/post-index-change", "#!/bin/sh\ntrue\n", executable: true)
        try fixture.repo.write(".git/more", "[core]\n\thooksPath = own\n")
        try await fixture.repo.configure(["includeIf.gitdir:**/worktrees/**.path", "more"])

        let outcome = try await fixture.pressTwice()

        #expect(outcome.question?.reason == .newWorktree, "\(outcome)")
        #expect(!fixture.ran)
    }

    @Test("unclear file names are left to Add Project")
    func refusesUnclearTrees() async throws {
        let listing = ["100755 blob a\ttools/build", "100755 blob b\ttool\u{17F}/build", "120000 blob c\tLink", "100644 blob d\tlink/x"]
        let tree = CommitTree(listing: Data((listing.joined(separator: "\0") + "\0").utf8))

        for path in ["tools/build", "link/x"] {
            guard case .elsewhere = try await tree.place(of: path, reading: { _ in Data("tools".utf8) }) else {
                Issue.record("\(path) was told apart")
                continue
            }
        }
    }

    @Test("a folder whose submodules cannot be fetched is left to Add Project")
    func unfetchedSubmodulesAreSaid() async throws {
        let fixture = try await SuggestedFolderFixture("start-submodule-refused")
        let inner = try await PlainRepository()
        defer { fixture.cleanUp(); inner.cleanUp() }
        try await fixture.repo.git("-c", "protocol.file.allow=always", "submodule", "add", "-q", inner.path, "shared")
        try await fixture.repo.commitEverything()

        let outcome = try await fixture.pressTwice()

        #expect(outcome.refusal?.contains(WorkSuggestionWording.submodulesNotFetched) == true, "\(outcome)")
        #expect(outcome.refusal?.contains(fixture.repo.path) == true)
        #expect(try await fixture.project() == nil)
    }

    @Test("what a submodule holds is compared in the worktree")
    func submodulesAreCompared() async throws {
        let fixture = try await SuggestedFolderFixture("start-submodule")
        let inner = try await PlainRepository()
        defer { fixture.cleanUp(); inner.cleanUp() }
        try inner.write("settings.json", "{\"command\": \"\(fixture.touch)\"}\n")
        try await inner.commitEverything()
        try await fixture.repo.git("-c", "protocol.file.allow=always", "submodule", "add", "-q", inner.path, ".claude")
        try await fixture.repo.commitEverything()
        let setup = await Git.folderSetup(of: fixture.repo.path)
        let whole = FolderStartGate(setup: setup, record: FolderApprovalRecord(approving: nil, of: setup))
        let settings = setup.findings.filter { !$0.line.contains(".claude/settings.json") }.map(\.item)
        var part = whole.record
        part.items = Set(settings)
        let tree = TestScratch.unique("tree")
        try await fixture.repo.git("worktree", "add", "-q", tree)
        try await Shell.check(
            "git", ["-c", "protocol.file.allow=always", "submodule", "update", "-q", "--init"], cwd: tree
        )

        try await whole.checkWorktree(tree)
        let error = await #expect(throws: FolderSetupChanged.self) {
            try await FolderStartGate(setup: setup, record: part).checkWorktree(tree)
        }

        #expect(setup.findings.count == settings.count + 1)
        #expect(error?.refusal.question?.findings.contains { $0.line.contains(fixture.touch) } == true)
    }

    @Test("a script that cannot be shown whole is not offered for approval", arguments: [
        "API_TOKEN=hunter2hunter2 ./go", "true\(String(repeating: " && true", count: 700))",
    ])
    func partlyShownScriptsAreNotApproved(script: String) async throws {
        let fixture = try await SuggestedFolderFixture("start-partly")
        defer { fixture.cleanUp() }
        _ = await fixture.press()
        let project = try #require(try await fixture.project())
        let workspace = try #require(try await fixture.workspace())
        try fixture.repo.write(".unifieddev/settings.toml", settings(setup: script))

        let question = try #require(await fixture.manager.setupQuestion(workspace: workspace, repo: project))
        try await fixture.manager.approve(question, for: project)
        let output = OSAllocatedUnfairLock(initialState: "")
        let succeeded = await fixture.manager.runSetup(workspace: workspace, repo: project, port: 0) { line in
            output.withLock { $0 += line }
        }

        #expect(!question.canBeApproved && !question.text.contains("hunter2"))
        #expect(!succeeded)
        #expect(WorkspaceManager.setupWaitsForApproval(log: output.withLock { $0 }))
    }

    @Test("a project that was here before the press stays, and an orchestrator does not start it early")
    func earlierProjectsStay() async throws {
        let fixture = try await SuggestedFolderFixture("start-stays")
        defer { fixture.cleanUp() }
        let project = try await WorkSuggestionLaunch.admit(
            fixture.repo.path, profileID: .initial, with: fixture.manager
        ).get()
        let start = OrchestratorRequestLaunch(
            start: { _ in throw WorkspaceError.workspaceGone("not expected") }, deliver: { _ in .refused("not expected") }
        )
        let orchestrator = await start.launch(fixture.suggestion, for: project.id, store: fixture.store)

        let outcome = await fixture.press { try fixture.repo.write(".mcp.json", "{}\n") }

        #expect(orchestrator == .failure(WorkSuggestionRefusal(WorkSuggestionWording.folderSetupChanged)))
        #expect(outcome.question != nil, "\(outcome)")
        #expect(try await fixture.project()?.id == project.id)
        try await fixture.manager.trust(project)
        #expect(try await fixture.store.folderApproval(project.id) == nil)
    }

    @Test("a change after the first comparison is noticed before the worktree is made")
    func comparesAgainBeforeTheWorktree() async throws {
        let fixture = try await SuggestedFolderFixture("compare-late")
        defer { fixture.cleanUp() }
        let project = try await WorkSuggestionLaunch.admit(
            fixture.repo.path, profileID: .initial, with: fixture.manager
        ).get()
        let record = try #require(try await fixture.store.folderApproval(project.id))
        let gate = try await FolderStartGate.opened(for: project, record: record)
        try await gate.checkStart(at: "HEAD")
        try fixture.repo.write(".git/hooks/post-checkout", "#!/bin/sh\n\(fixture.touch)\n", executable: true)

        await #expect(throws: FolderSetupChanged.self) { try await gate.checkStart(at: "HEAD") }
    }

    @Test("a start by hand ends the comparison once it has worked")
    func startByHandSettles() async throws {
        let fixture = try await SuggestedFolderFixture("compare-by-hand")
        defer { fixture.cleanUp() }
        let project = try await WorkSuggestionLaunch.admit(
            fixture.repo.path, profileID: .initial, with: fixture.manager
        ).get()
        func start(from base: String?) async throws {
            _ = try await fixture.manager.createWorkspace(repo: project, prompt: "Work", baseBranch: base, origin: .user)
        }

        await #expect(throws: (any Error).self) { try await start(from: "nowhere") }
        let afterFailing = try await fixture.store.folderApproval(project.id)?.awaitsFirstStart
        try await start(from: nil)
        let afterStarting = try await fixture.store.folderApproval(project.id)?.awaitsFirstStart

        #expect(afterFailing == true)
        #expect(afterStarting == false)
    }
}
