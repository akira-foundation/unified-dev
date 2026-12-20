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

    private var olderRow: AgentError {
        AgentError.notStarted(
            message: "Could not enter the working directory \(path) for /usr/local/bin/claude: No such file or directory."
        )
    }

    private let oldestRow = AgentError.notStarted(
        message: "Could not start the process for /usr/local/bin/claude: No such file or directory."
    )

    private let foundationWording = AgentError.notStarted(
        message: "The file \u{201C}harbour-mouth\u{201D} could not be opened because there is no such file."
    )

    private let noCLI = AgentError.notStarted(message: "Unified Dev could not find the agent's command.")
    private let refusedSignIn = AgentError.notStarted(message: "The account for this project is signed out.")

    @Test("a row recorded before the folder had a row of its own reads as the folder missing while it is gone")
    func olderRowReadsAsMissingFolder() {
        for older in [olderRow, oldestRow, foundationWording] {
            let exit = MissingWorktreeLaunch.row(AgentExit.decode(older.raw), folderMissingAt: path)

            #expect(exit.missingWorktreePath == path)
            #expect(exit.title == "Folder missing")
            #expect(exit.advice.contains("Recreate Folder"))
            #expect(exit.detail.localizedCaseInsensitiveContains("no such file"))
        }
    }

    @Test("an older row that only names the folder keeps its own cause")
    func olderRowNamingTheFolder() {
        let named = AgentError.notStarted(message: "The account for this project is signed out, in \(path).")
        let exit = AgentExit.decode(named.raw)

        #expect(MissingWorktreeLaunch.row(exit, folderMissingAt: path) == exit)
    }

    @Test("the same older row reads as it was once the folder is back")
    func olderRowWithTheFolderBack() {
        let exit = MissingWorktreeLaunch.row(AgentExit.decode(olderRow.raw), folderMissingAt: nil)

        #expect(exit.missingWorktreePath == nil)
        #expect(exit.title == "Not sent")
    }

    @Test("a missing folder row recorded since reads as not sent, with no actions, once the folder is back")
    func newerRowWithTheFolderBack() throws {
        let refused = try #require(MissingWorktreeLaunch.refusal(cwd: path, inWorkspace: true) { _ in false })
        let exit = MissingWorktreeLaunch.row(AgentExit.decode(refused.raw), folderMissingAt: nil)

        #expect(exit.missingWorktreePath == nil)
        #expect(exit.title == "Not sent")
        #expect(exit.summary.contains("was not on disk when this message was sent: \(path)"))
        #expect(exit.detail == path)
        #expect(!exit.summary.contains("not on disk any more"))
    }

    @Test("a start that failed for a reason that is not the folder keeps its own cause")
    func otherNotStartedRowsKeepTheirCause() {
        for other in [noCLI, refusedSignIn, AgentError.notStarted(message: DeliveryAbandonment.stoppedBeforeSending)] {
            let exit = AgentExit.decode(other.raw)
            #expect(MissingWorktreeLaunch.row(exit, folderMissingAt: path) == exit)
        }
    }

    @Test("a crash or a refusal from the agent is not taken for a missing folder")
    func otherCausesStayAsTheyWere() {
        let crash = AgentExit(status: 1, cause: .reported("rate limited"), detail: "rate limited")
        #expect(MissingWorktreeLaunch.row(crash, folderMissingAt: path) == crash)
    }

    @Test("the advice says nothing is cut while the remote cannot be reached")
    func adviceNamesTheRefusal() throws {
        let refused = try #require(MissingWorktreeLaunch.refusal(cwd: path, inWorkspace: true) { _ in false })
        #expect(AgentExit.decode(refused.raw).advice.contains("while the remote cannot be reached nothing is cut"))
    }

    @Test("rows are given the folder only when it is missing and an error row is drawn")
    func folderForRows() {
        #expect(MissingWorktreeLaunch.folderForRows(hasErrorRow: true, workspacePath: path) { true } == path)
        #expect(MissingWorktreeLaunch.folderForRows(hasErrorRow: true, workspacePath: path) { false } == nil)
        #expect(MissingWorktreeLaunch.folderForRows(hasErrorRow: false, workspacePath: path) { true } == nil)
        #expect(MissingWorktreeLaunch.folderForRows(hasErrorRow: true, workspacePath: nil) { true } == nil)
    }

    private func chat(
        _ id: String, held: Bool = false, kind: MessageKind? = .error, _ payload: Data?,
        waiting: Delivery.State? = .pending
    ) -> MissingWorktreeLaunch.ResendCandidate {
        .init(id: SessionID(id), heldByOwner: held, lastRowKind: kind, lastRowPayload: payload, firstWaiting: waiting)
    }

    private func resent(
        _ chats: [MissingWorktreeLaunch.ResendCandidate], askedFrom: String? = nil, recreated: Bool = true
    ) -> [SessionID] {
        MissingWorktreeLaunch.chatsToResend(
            chats, askedFrom: askedFrom.map { SessionID($0) }, recreatedFolder: recreated ? path : nil
        )
    }

    private var refusedRow: Data? {
        MissingWorktreeLaunch.refusal(cwd: path, inWorkspace: true) { _ in false }?.raw
    }

    @Test("chats whose message was refused for the folder are resent, old rows and new alike")
    func missingFolderChatsAreResent() {
        let chats = [chat("new", refusedRow), chat("old", olderRow.raw), chat("oldest", oldestRow.raw)]
        #expect(resent(chats) == [SessionID("new"), SessionID("old"), SessionID("oldest")])
    }

    @Test("a message that may already have reached the agent is left for the owner, even in the asking chat")
    func uncertainMessagesAreNotResent() {
        #expect(resent([chat("a", refusedRow, waiting: .uncertain), chat("b", refusedRow, waiting: nil)]).isEmpty)
        #expect(resent([chat("a", refusedRow, waiting: .uncertain)], askedFrom: "a").isEmpty)
    }

    @Test("a chat the owner stopped keeps its messages, even when it asked")
    func heldChatsAreNotResent() {
        #expect(resent([chat("a", held: true, refusedRow)]).isEmpty)
        #expect(resent([chat("a", held: true, refusedRow)], askedFrom: "a").isEmpty)
    }

    @Test("a chat that failed or was stopped for another reason is not resent on its own")
    func otherFailuresAreNotResent() {
        let stopped = AgentError.notStarted(message: DeliveryAbandonment.stoppedBeforeSending).raw
        let crash = Data(#"{"type":"error","status":1,"stderr":"rate limited"}"#.utf8)
        let chats = [
            chat("stopped", stopped), chat("cli", noCLI.raw), chat("sign-in", refusedSignIn.raw),
            chat("crash", crash), chat("result", kind: .result, refusedRow), chat("empty", kind: nil, nil),
        ]
        #expect(resent(chats).isEmpty)
    }

    @Test("with the folder already there, only the asking chat is resent")
    func folderAlreadyThereResendsOnlyTheAskingChat() {
        let chats = [chat("asking", refusedRow), chat("other", refusedRow), chat("old", olderRow.raw)]
        #expect(resent(chats, askedFrom: "asking", recreated: false) == [SessionID("asking")])
        #expect(resent(chats, recreated: false).isEmpty)
    }

    @Test("the chat whose own Recreate Folder was chosen is resent whatever its last row, and only once")
    func theAskingChatIsResentOnce() {
        let asking = chat("asking", noCLI.raw)
        #expect(resent([asking, asking], askedFrom: "asking") == [SessionID("asking")])
    }
}
