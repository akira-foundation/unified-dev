import SwiftUI
import Core

struct WorkSuggestionCardView: View {
    var suggestion: WorkSuggestion
    var chatIsSubagent: Bool

    @Environment(AppModel.self) private var app

    @State private var isPressing = false
    @State private var destination: WorkSuggestionDestination?
    @State private var hasSurveyed = false
    @State private var openingFailure: String?

    private struct SurveyKey: Hashable {
        var state: WorkSuggestion.State
        var target: WorkSuggestion.Target
        var chosen: ProfileID?
        var active: ProfileID
        var profiles: [Profile]
    }

    private var surveyKey: SurveyKey {
        SurveyKey(
            state: suggestion.state, target: suggestion.target, chosen: app.suggestionProfiles[suggestion.id],
            active: app.activeProfileID, profiles: app.profiles
        )
    }

    private var isWaitingForSurvey: Bool {
        suggestion.state == .pending && app.profiles.count > 1 && !hasSurveyed
    }

    var body: some View {
        let question = app.suggestionQuestions[suggestion.id]
        WorkSuggestionCardBody(
            suggestion: suggestion,
            context: .of(
                suggestion, workspaces: app.workspaces, repos: app.repos, chatIsSubagent: chatIsSubagent,
                question: question, destination: destination, profiles: app.profiles
            ),
            isPressing: isPressing || isWaitingForSurvey,
            openingFailure: openingFailure,
            onPress: { press($0, shown: question, toward: destination?.plan) },
            onOpenStarted: { app.openStartedSuggestion(suggestion) },
            onChooseProfile: { app.suggestionProfiles[suggestion.id] = $0 },
            onOpenProfile: openProfile
        )
        .padding(.horizontal, TranscriptLayout.inset)
        .padding(.vertical, TranscriptLayout.block)
        .task(id: surveyKey) { await followDestination() }
    }

    private func followDestination() async {
        guard suggestion.state == .pending, let store = app.store else {
            destination = nil
            hasSurveyed = false
            return
        }
        var changes = store.changes(of: [.settings, .repos, .sessions]).makeAsyncIterator()
        repeat {
            await survey(store)
        } while await changes.next() != nil
    }

    private func survey(_ store: Store) async {
        do {
            let found = try await WorkSuggestionDestination.of(
                suggestion, chosen: app.suggestionProfiles[suggestion.id], active: app.activeProfileID, store: store
            )
            guard !Task.isCancelled else { return }
            if destination != found { destination = found }
            hasSurveyed = true
        } catch {
            hasSurveyed = false
        }
    }

    private func openProfile(_ profile: Profile) {
        guard !isPressing else { return }
        isPressing = true
        Task {
            openingFailure = await app.openProfileToOthers(profile.id)
            isPressing = false
        }
    }

    private func press(
        _ action: WorkSuggestionCard.Action, shown question: RepositorySetupQuestion?,
        toward plan: WorkSuggestionDestination.Plan?
    ) {
        guard !isPressing else { return }
        isPressing = true
        Task {
            switch action.press {
            case .start(let choice): await app.startSuggestion(suggestion.id, as: choice, toward: plan)
            case .startAsShown:
                await app.startSuggestion(
                    suggestion.id, as: .newWorkspace, toward: plan, approving: question?.approval
                )
            case .startWithoutScripts:
                await app.startSuggestion(
                    suggestion.id, as: .newWorkspace, toward: plan, approving: question?.approval.withoutScripts
                )
            case .openDraft: await app.openSuggestionAsDraft(suggestion)
            case .dismiss: await app.dismissSuggestion(suggestion.id)
            }
            isPressing = false
        }
    }
}
