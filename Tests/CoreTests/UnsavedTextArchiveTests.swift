import Foundation
import Synchronization
import Testing
@testable import Core

@Suite("Archiving while text typed in the editor is not saved", .tags(.git, .destructive), .scratchDirectory)
struct UnsavedTextArchiveTests {
    private final class Editor: Sendable {
        private let drafts = Mutex<[String: SourceDraft]>([:])

        func type(_ text: String, at path: String) throws {
            let baseline = try FileEditor.read(path)
            drafts.withLock { $0[path] = SourceDraft(baseline: baseline, text: text) }
        }

        func closeEverything() { drafts.withLock { $0 = [:] } }

        var reading: UnsavedText.Reading {
            { worktree in
                let paths = self.drafts.withLock { SourceDraft.unsavedPaths(in: $0) }
                return UnsavedText.files(among: paths, in: worktree)
            }
        }
    }

    private struct Fixture {
        let repo: TempRepo
        let registered: Repo
        let editor = Editor()
        let manager: WorkspaceManager
        let workspace: Workspace

        init(script: String = "", unsavedText: UnsavedText.Reading? = nil) async throws {
            repo = try await TempRepo()
            if !script.isEmpty {
                try repo.write(".conductor/settings.toml", "[scripts]\narchive = '''\n\(script)\n'''\n")
            }
            manager = WorkspaceManager(
                store: try makeTestStore("unsaved-text"), unsavedText: unsavedText ?? editor.reading
            )
            registered = try await manager.addRepository(at: repo.path)
            workspace = try await manager.createWorkspace(repo: registered, prompt: "Type something")
        }

        var file: String { workspace.path + "/README.md" }

        func isStillThere() async throws -> Bool {
            let state = try await manager.store.workspace(id: workspace.id)?.state
            return FileManager.default.fileExists(atPath: file) && state == .active
        }
    }

    @Test("a clean worktree with text not saved refuses an archive nobody was asked about, and names the file")
    func refusesUnattended() async throws {
        let fixture = try await Fixture()
        defer { fixture.repo.cleanUp() }
        try fixture.editor.type("hello, and more\n", at: fixture.file)

        let failure = await #expect(throws: WorkspaceError.self) {
            try await fixture.manager.archive(
                workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false
            )
        }

        guard case .unsafeToArchive(let report)? = failure else {
            Issue.record("the archive went ahead or failed for another reason")
            return
        }
        #expect(report.unsavedFiles == ["README.md"])
        #expect(!report.isRestorableFromBranch)
        #expect(report.losses == ["text typed and not saved in 1 file: README.md"])
        #expect(try await fixture.isStillThere())

        fixture.editor.closeEverything()
        try await fixture.manager.archive(
            workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false
        )
        #expect(try await !fixture.isStillThere())
    }

    @Test("text typed after the question, in a file it did not name, stops the archive that was confirmed")
    func typedAfterTheQuestion() async throws {
        let fixture = try await Fixture()
        defer { fixture.repo.cleanUp() }
        let shown = try await fixture.manager.safetyReport(
            workspace: fixture.workspace, repo: fixture.registered
        )
        try fixture.editor.type("late\n", at: fixture.file)

        let failure = await #expect(throws: WorkspaceError.self) {
            try await fixture.manager.archive(
                workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false, force: true, shown: shown
            )
        }
        guard case .unsafeToArchive(let fresh)? = failure else {
            Issue.record("the archive did not ask again")
            return
        }
        #expect(try await fixture.isStillThere())

        try await fixture.manager.archive(
            workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false, force: true, shown: fresh
        )
        #expect(try await !fixture.isStillThere())
    }

    @Test("text typed while the archive script runs is found before the worktree goes", arguments: [false, true])
    func typedWhileTheScriptRuns(force: Bool) async throws {
        let ran = TestScratch.unique("script-ran")
        let fixture = try await Fixture(script: "echo ran >> '\(ran)'") { _ in
            FileManager.default.fileExists(atPath: ran) ? ["README.md"] : []
        }
        defer { fixture.repo.cleanUp() }

        let failure = await #expect(throws: WorkspaceError.self) {
            try await fixture.manager.archive(
                workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false, force: force,
                shown: force ? WorkspaceSafetyReport() : nil
            )
        }
        guard case .unsafeToArchive(let fresh)? = failure else {
            Issue.record("the archive removed the worktree")
            return
        }
        #expect(fresh.unsavedFiles == ["README.md"])
        #expect(fresh.archiveScriptHasRun)
        #expect(try await fixture.isStillThere())
    }

    @Test("the last look comes after every check, so text that arrives during them is still found")
    func lastLook() async throws {
        let looks = Mutex(0)
        let fixture = try await Fixture { _ in
            looks.withLock { $0 += 1; return $0 } <= 2 ? [] : ["README.md"]
        }
        defer { fixture.repo.cleanUp() }

        await #expect(throws: WorkspaceError.self) {
            try await fixture.manager.archive(
                workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false
            )
        }
        #expect(try await fixture.isStillThere())
    }

    @Test("a file the question did not name stops the archive when git cannot read the worktree")
    func unreadableWorktree() async throws {
        let fixture = try await Fixture()
        defer { fixture.repo.cleanUp() }
        try fixture.editor.type("typed\n", at: fixture.file)
        let index = try await Git.run(["rev-parse", "--git-path", "index"], in: fixture.workspace.path).stdout
        try Data("broken".utf8).write(to: URL(filePath: index.trimmingCharacters(in: .whitespacesAndNewlines)))
        _ = await #expect(throws: (any Error).self) {
            try await fixture.manager.safetyReport(workspace: fixture.workspace, repo: fixture.registered)
        }

        let failure = await #expect(throws: WorkspaceError.self) {
            try await fixture.manager.archive(
                workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false, force: true,
                shownUnsavedFiles: ["notes.md"]
            )
        }
        guard case .unsafeToArchive(let found)? = failure else {
            Issue.record("the archive did not ask again")
            return
        }
        #expect(found.unsavedFiles == ["README.md"])
        #expect(try await fixture.isStillThere())
    }

    @Test("archive anyway, pressed while checking, covers only the files the question named")
    func pressedWhileChecking() async throws {
        let fixture = try await Fixture()
        defer { fixture.repo.cleanUp() }
        try fixture.editor.type("typed\n", at: fixture.file)
        let fresh = try await fixture.manager.safetyReport(
            workspace: fixture.workspace, repo: fixture.registered
        )

        await #expect(throws: WorkspaceError.self) {
            try await fixture.manager.archive(
                workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false, force: true,
                shown: fresh, shownUnsavedFiles: []
            )
        }
        #expect(try await fixture.isStillThere())

        try await fixture.manager.archive(
            workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false, force: true,
            shown: fresh, shownUnsavedFiles: ["README.md"]
        )
        #expect(try await !fixture.isStillThere())
    }

    @Test("text that is there from the start is refused before the archive script runs", arguments: [false, true])
    func refusedBeforeTheScript(force: Bool) async throws {
        let ran = TestScratch.unique("script-ran")
        let fixture = try await Fixture(script: "echo ran >> '\(ran)'")
        defer { fixture.repo.cleanUp() }
        try fixture.editor.type("typed\n", at: fixture.file)

        await #expect(throws: WorkspaceError.self) {
            try await fixture.manager.archive(
                workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false, force: force,
                shownUnsavedFiles: []
            )
        }
        #expect(!FileManager.default.fileExists(atPath: ran))
    }

    @Test("a script that ran is not run again, even when the next question could not check anything")
    func scriptRunsOnce() async throws {
        let ran = TestScratch.unique("script-ran")
        let fixture = try await Fixture(script: "echo ran >> '\(ran)'")
        defer { fixture.repo.cleanUp() }
        var after = WorkspaceSafetyReport()
        after.archiveScriptHasRun = true
        let request = ArchiveRequest(workspace: fixture.workspace, report: after)
        for fresh in [WorkspaceSafetyReport(), nil] {
            #expect(request.askingWithoutPullRequests(report: fresh).report.archiveScriptHasRun)
        }

        try await fixture.manager.archive(
            workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false, force: true,
            archiveScriptHasRun: true
        )
        #expect(!FileManager.default.fileExists(atPath: ran))
        #expect(try await !fixture.isStillThere())
    }

    @Test("a folder git no longer knows still names the text, because its editor goes with the workspace")
    func preservedFolder() async throws {
        let fixture = try await Fixture()
        defer { fixture.repo.cleanUp() }
        try fixture.editor.type("typed\n", at: fixture.file)
        try FileManager.default.removeItem(atPath: fixture.workspace.path + "/.git")

        let report = try await fixture.manager.safetyReport(
            workspace: fixture.workspace, repo: fixture.registered
        )
        #expect(report.preservedFolderPath == fixture.workspace.path)
        #expect(report.unsavedFiles == ["README.md"])
        #expect(!report.isSafeToDiscard)
        await #expect(throws: WorkspaceError.self) {
            try await fixture.manager.archive(
                workspace: fixture.workspace, repo: fixture.registered, deleteBranch: false
            )
        }
        #expect(try await fixture.isStillThere())
    }
}
