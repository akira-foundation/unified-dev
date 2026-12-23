import Foundation
import Testing
@testable import Core

@Suite("A card that asks about a repository's own setup")
struct WorkSuggestionCardQuestionTests {
    private let question = RepositorySetupQuestion(
        findings: [RepositorySetupFinding(setting: RepositoryConfigEntry(name: "core.pager", value: "sh /tmp/evil.sh"))],
        hasChanged: false,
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

    @Test("a question belongs to a folder that still waits, and to nothing else")
    func onlyAWaitingFolder() {
        let project = suggestion(target: .project(RepoID("parsekit")))

        #expect(WorkSuggestionCard.question(for: suggestion(target: .folder("/tmp/x")), in: context(question)) == question)
        #expect(WorkSuggestionCard.question(for: project, in: context(question)) == nil)
        #expect(WorkSuggestionCard.offers(for: project, in: context(question)).map(\.action) == [.newWorkspace, .dismiss])
    }

    @Test("the card says when the setup changed after the question")
    func saysWhatChanged() {
        let again = RepositorySetupQuestion(findings: question.findings, hasChanged: true, approval: question.approval)

        #expect(WorkSuggestionWording.question(again).contains("changed after you were asked"))
        #expect(!WorkSuggestionWording.question(question).contains("changed"))
    }
}
