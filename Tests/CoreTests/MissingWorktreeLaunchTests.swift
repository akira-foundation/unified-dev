import Testing
import Foundation
@testable import Core

@Suite("Launching an agent in a folder that is gone")
struct MissingWorktreeLaunchTests {
    private let path = "/Users/someone/unifieddev/workspaces.noindex/lighthouse/harbour-mouth"

    @Test("a folder that is there lets the agent start")
    func presentFolderStarts() {
        #expect(MissingWorktreeLaunch.refusal(cwd: path, inWorkspace: true) { _ in true } == nil)
    }

    @Test("a chat outside any workspace is never refused, whatever its folder")
    func chatOutsideAWorkspaceStarts() {
        #expect(MissingWorktreeLaunch.refusal(cwd: path, inWorkspace: false) { _ in false } == nil)
    }

    @Test("a folder that is gone is refused before any process starts, and the row names the path")
    func missingFolderIsRefused() throws {
        let refusal = try #require(MissingWorktreeLaunch.refusal(cwd: path, inWorkspace: true) { _ in false })
        let exit = AgentExit.decode(refusal.raw)

        #expect(exit.cause == .worktreeMissing(path: path))
        #expect(exit.missingWorktreePath == path)
        #expect(exit.title == "Folder missing")
        #expect(exit.summary.contains(path))
    }

    @Test("the whole path is in the detail, because the summary line is cut to fit the row")
    func wholePathIsInTheDetail() throws {
        let refusal = try #require(MissingWorktreeLaunch.refusal(cwd: path, inWorkspace: true) { _ in false })
        let exit = AgentExit.decode(refusal.raw)

        #expect(exit.detail == path)
        #expect(exit.hasDetail)
    }

    @Test("the advice offers both ways out and says trying again will not help")
    func adviceOffersBothWaysOut() throws {
        let refusal = try #require(MissingWorktreeLaunch.refusal(cwd: path, inWorkspace: true) { _ in false })
        let advice = AgentExit.decode(refusal.raw).advice

        #expect(advice.contains("Recreate Folder"))
        #expect(advice.contains("Archive Workspace"))
        #expect(advice.contains("will fail the same way"))
    }

    @Test("only the missing folder row carries a path to recreate")
    func otherRowsCarryNoPath() {
        let notStarted = AgentExit.decode(AgentError.notStarted(message: "The agent process could not start.").raw)
        #expect(notStarted.missingWorktreePath == nil)
    }

    private let olderRow = AgentError.notStarted(
        message: "The file \u{201C}harbour-mouth\u{201D} could not be opened because there is no such file."
    )

    @Test("a row recorded before the folder had a row of its own reads as the folder missing while it is gone")
    func olderRowReadsAsMissingFolder() {
        let exit = MissingWorktreeLaunch.row(AgentExit.decode(olderRow.raw), folderMissingAt: path)

        #expect(exit.missingWorktreePath == path)
        #expect(exit.title == "Folder missing")
        #expect(exit.advice.contains("Recreate Folder"))
        #expect(exit.detail.contains("no such file"))
    }

    @Test("the same older row reads as it was once the folder is back")
    func olderRowWithTheFolderBack() {
        let exit = MissingWorktreeLaunch.row(AgentExit.decode(olderRow.raw), folderMissingAt: nil)

        #expect(exit.missingWorktreePath == nil)
        #expect(exit.title == "Not sent")
    }

    @Test("a crash or a refusal from the agent is not taken for a missing folder")
    func otherCausesStayAsTheyWere() {
        let crash = AgentExit(status: 1, cause: .reported("rate limited"), detail: "rate limited")
        #expect(MissingWorktreeLaunch.row(crash, folderMissingAt: path) == crash)
    }

    @Test("a chat whose last row is the missing folder is waiting for it, old row or new")
    func chatsAwaitingTheFolder() {
        let newer = MissingWorktreeLaunch.refusal(cwd: path, inWorkspace: true) { _ in false }?.raw

        #expect(MissingWorktreeLaunch.awaitsFolder(lastRowKind: .error, payload: newer, folder: path))
        #expect(MissingWorktreeLaunch.awaitsFolder(lastRowKind: .error, payload: olderRow.raw, folder: path))
    }

    @Test("a chat whose last row is anything else is left alone")
    func chatsNotAwaitingTheFolder() {
        let crash = Data(#"{"type":"error","status":1,"stderr":"rate limited"}"#.utf8)

        #expect(!MissingWorktreeLaunch.awaitsFolder(lastRowKind: .error, payload: crash, folder: path))
        #expect(!MissingWorktreeLaunch.awaitsFolder(lastRowKind: .result, payload: olderRow.raw, folder: path))
        #expect(!MissingWorktreeLaunch.awaitsFolder(lastRowKind: nil, payload: nil, folder: path))
    }
}
