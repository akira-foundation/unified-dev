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
}
