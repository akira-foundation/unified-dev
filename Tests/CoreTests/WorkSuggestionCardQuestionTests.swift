import Foundation
import Testing
@testable import Core

@Suite("A card that asks about a repository's own setup")
struct WorkSuggestionCardQuestionTests {
    private let question = RepositorySetupQuestion(
        findings: [RepositorySetupFinding(setting: RepositoryConfigEntry(name: "core.pager", value: "sh /tmp/evil.sh"))],
        reason: .firstPress,
        approval: RepositorySetupApproval(root: "/tmp/parsekit", fingerprint: "shown")
    )

    private func suggestion(target: WorkSuggestion.Target) -> WorkSuggestion {
        WorkSuggestion(
            workspaceID: nil, sessionID: SessionID("chat"), title: "Keep the last row", why: "It is dropped.",
            prompt: "Keep it.", target: target
        )
    }

    private func context(_ question: RepositorySetupQuestion?) -> WorkSuggestionCard.Context {
        WorkSuggestionCard.Context(projectName: "parsekit", workspaceName: nil, question: question)
    }

    @Test("with a question the card offers Add Anyway beside Dismiss, and without one Add Project and Start")
    func offers() {
        let folder = suggestion(target: .folder("/tmp/parsekit"))

        #expect(WorkSuggestionCard.offers(for: folder, in: context(question)).map(\.title) == ["Add Anyway", "Dismiss"])
        #expect(WorkSuggestionCard.offers(for: folder, in: context(nil)).map(\.title)
            == ["Add Project and Start", "Dismiss"])
        #expect(WorkSuggestionCard.Action.addAnyway.press == .startAsShown)
    }

    @Test("a folder with scripts can also be added without them")
    func offersWithoutScripts() {
        let scripts = RepositorySetupQuestion(
            findings: [RepositorySetupFinding(program: FolderProgram(kind: .setup, name: "setup", contents: Data("make".utf8)))],
            reason: .firstPress, approval: question.approval
        )
        let folder = suggestion(target: .folder("/tmp/parsekit"))

        #expect(WorkSuggestionCard.offers(for: folder, in: context(scripts)).map(\.title)
            == ["Add Anyway", "Add Without Scripts", "Dismiss"])
        #expect(WorkSuggestionCard.Action.addWithoutScripts.press == .startWithoutScripts)
        #expect(scripts.approval.withoutScripts != scripts.approval)
    }

    @Test("a question belongs to a folder that still waits, and to nothing else")
    func onlyAWaitingFolder() {
        let project = suggestion(target: .project(RepoID("parsekit")))

        #expect(WorkSuggestionCard.question(for: suggestion(target: .folder("/tmp/x")), in: context(question)) == question)
        #expect(WorkSuggestionCard.question(for: project, in: context(question)) == nil)
        #expect(WorkSuggestionCard.offers(for: project, in: context(question)).map(\.action) == [.newWorkspace, .dismiss])
    }

    @Test("while the question shows, the sentence kept with the suggestion does not, and a settled card has no question")
    func statusLine() {
        let kept = WorkSuggestion(
            stored: WorkSuggestionID("kept"), workspaceID: nil, sessionID: SessionID("chat"), anchorSeq: nil,
            title: "Keep the last row", why: "It is dropped.", prompt: "Keep it.", target: .folder("/tmp/parsekit"),
            state: .pending, failure: WorkSuggestionWording.setupAsksFirst, createdAt: Date(), decidedAt: nil
        )
        let dismissed = WorkSuggestion(
            stored: kept.id, workspaceID: nil, sessionID: kept.sessionID, anchorSeq: nil,
            title: kept.title, why: kept.why, prompt: kept.prompt, target: kept.target,
            state: .dismissed, failure: nil, createdAt: Date(), decidedAt: nil
        )

        #expect(WorkSuggestionCard.statusLine(for: kept, in: context(question)) == nil)
        #expect(WorkSuggestionCard.statusLine(for: kept, in: context(nil)) == WorkSuggestionWording.setupAsksFirst)
        #expect(WorkSuggestionCard.question(for: dismissed, in: context(question)) == nil)
        #expect(WorkSuggestionCard.statusLine(for: dismissed, in: context(question)) == "Dismissed")
    }

    @Test("the card says when the setup changed after the question")
    func saysWhatChanged() {
        let again = RepositorySetupQuestion(findings: question.findings, reason: .folderChanged, approval: question.approval)

        #expect(WorkSuggestionWording.question(again).contains("changed, so nothing was added"))
        #expect(!WorkSuggestionWording.question(question).contains("changed"))
    }
}
