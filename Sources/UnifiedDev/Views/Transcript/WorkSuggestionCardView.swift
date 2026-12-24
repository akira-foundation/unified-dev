import SwiftUI
import Core

struct WorkSuggestionCardView: View {
    var suggestion: WorkSuggestion
    var chatIsSubagent: Bool

    @Environment(AppModel.self) private var app

    @State private var isPressing = false

    var body: some View {
        let question = app.suggestionQuestions[suggestion.id]
        WorkSuggestionCardBody(
            suggestion: suggestion,
            context: .of(
                suggestion, workspaces: app.workspaces, repos: app.repos, chatIsSubagent: chatIsSubagent,
                question: question
            ),
            isPressing: isPressing,
            onPress: { press($0, shown: question) },
            onOpenStarted: { app.openStartedSuggestion(suggestion) }
        )
        .padding(.horizontal, TranscriptLayout.inset)
        .padding(.vertical, TranscriptLayout.block)
    }

    private func press(_ action: WorkSuggestionCard.Action, shown question: RepositorySetupQuestion?) {
        guard !isPressing else { return }
        isPressing = true
        Task {
            switch action.press {
            case .start(let choice): await app.startSuggestion(suggestion.id, as: choice)
            case .startAsShown:
                await app.startSuggestion(suggestion.id, as: .newWorkspace, approving: question?.approval)
            case .startWithoutScripts:
                await app.startSuggestion(suggestion.id, as: .newWorkspace, approving: question?.approval.withoutScripts)
            case .openDraft: await app.openSuggestionAsDraft(suggestion)
            case .dismiss: await app.dismissSuggestion(suggestion.id)
            }
            isPressing = false
        }
    }
}
