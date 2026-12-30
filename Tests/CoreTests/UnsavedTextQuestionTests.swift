import Foundation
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
}
