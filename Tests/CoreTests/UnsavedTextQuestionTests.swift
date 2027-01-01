import Foundation
import Synchronization
import Testing
@testable import Core

@Suite("Naming the files whose text an archive would lose", .scratchDirectory)
struct UnsavedTextQuestionTests {
    @Test("a file typed in after the question was asked is asked about again")
    func asksAgain() throws {
        let workspace = Workspace(
            repoID: .new(), name: "Harbour", branch: "harbour", path: "/tmp/harbour", baseBranch: "main"
        )
        var shown = WorkspaceSafetyReport()
        shown.unsavedFiles = ["a.swift"]
        var fresh = shown
        let request = ArchiveRequest(workspace: workspace, report: shown)
        #expect(request.reconfirmation(isAgentMidTurn: false, report: fresh) == nil)
        fresh.unsavedFiles = ["a.swift", "b.swift"]
        let again = try #require(request.reconfirmation(isAgentMidTurn: false, report: fresh))
        #expect(again.message.contains("2 files: a.swift, b.swift"))
    }

    @Test("the question names the files, while it is checking, after it, and when the check failed")
    func theQuestionNamesThem() {
        let workspace = Workspace(
            repoID: .new(), name: "Harbour", branch: "harbour", path: "/tmp/harbour", baseBranch: "main"
        )
        let files = ["Sources/App.swift", "notes.md"]
        var report = WorkspaceSafetyReport()
        report.unsavedFiles = files
        let opening = ArchiveSequence.opening(
            workspace, hazards: ArchiveHazards(), unsavedFiles: files, allowsConfirmation: true
        )
        let steps = [
            ArchiveCheck.checked(report), .couldNotCheck(problem: "git is not answering.", unsavedFiles: files),
        ].map {
            ArchiveSequence.afterChecking(
                $0, workspace: workspace, deleteBranch: nil, hazards: ArchiveHazards(),
                alwaysConfirm: false, allowsConfirmation: true
            )
        }

        let asked = (opening + steps.flatMap(\.updates)).compactMap(\.request)
        #expect(asked.count == 3)
        for request in asked {
            #expect(request.isDestructive)
            #expect(request.message.contains("text typed and not saved in 2 files: Sources/App.swift, notes.md"))
        }
        #expect(steps.first?.refusal?.contains("Sources/App.swift, notes.md") == true)
    }

    @Test("only files inside that worktree count, whatever path they were opened by")
    func onlyThisWorktree() throws {
        let root = TestScratch.unique("worktrees")
        let worktree = root + "/lisbon"
        let link = root + "/link"
        try FileManager.default.createDirectory(atPath: worktree + "/src", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: worktree)

        #expect(UnsavedText.files(
            among: [
                worktree + "/src/b.swift", worktree + "/a.swift", root + "/lisbon-2/c.swift", root + "/d.swift",
                link + "/src/e.swift", worktree + "/../porto/f.swift", worktree,
            ],
            in: worktree
        ) == ["a.swift", "src/b.swift", "src/e.swift"])
        #expect(UnsavedText.files(among: [worktree + "/a.swift"], in: link) == ["a.swift"])
        #expect(UnsavedText.files(among: ["/etc/hosts"], in: "").isEmpty)
        #expect(UnsavedText.files(among: ["/Work/Lisbon/a.swift"], in: "/work/lisbon") == ["a.swift"])
    }

    @Test("a file is named once, whether its text is in the editor or in a review comment")
    func commentsCount() {
        #expect(UnsavedText.files(
            among: ["/work/lisbon/a.swift", "/work/lisbon/b.swift"], commentsOn: ["b.swift", "c.swift"],
            in: "/work/lisbon"
        ) == ["a.swift", "b.swift", "c.swift"])
    }

    @Test("a review comment not saved holds the archive, and one already saved does not", .tags(.git, .destructive))
    func commentHoldsTheArchive() async throws {
        let repo = try await TempRepo()
        defer { repo.cleanUp() }
        let drafts = Mutex(["README.md": "why this line?"])
        let saved = Mutex<[ReviewComment]>([])
        let manager = WorkspaceManager(store: try makeTestStore("unsaved-comment")) { worktree in
            UnsavedText.files(
                among: [],
                commentsOn: ReviewCommentDiscard.files(
                    drafts: drafts.withLock { $0 }, rewrites: [:], comments: saved.withLock { $0 }
                ),
                in: worktree
            )
        }
        let registered = try await manager.addRepository(at: repo.path)
        let workspace = try await manager.createWorkspace(repo: registered, prompt: "Review me")

        await #expect(throws: WorkspaceError.self) {
            try await manager.archive(workspace: workspace, repo: registered, deleteBranch: false)
        }
        #expect(FileManager.default.fileExists(atPath: workspace.path))

        let comment = ReviewComment(
            workspaceID: workspace.id, filePath: "README.md", anchor: ReviewCommentAnchor(line: 1, text: "a"),
            body: "why this line?"
        )
        try await manager.store.upsert(comment)
        saved.withLock { $0 = [comment] }
        drafts.withLock { $0 = [:] }
        try await manager.archive(workspace: workspace, repo: registered, deleteBranch: false)
        #expect(!FileManager.default.fileExists(atPath: workspace.path))
        #expect(try await manager.store.reviewComments(workspaceID: workspace.id).map(\.id) == [comment.id])
    }
}
