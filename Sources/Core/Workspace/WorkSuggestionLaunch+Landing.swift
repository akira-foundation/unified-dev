import Foundation

extension WorkSuggestionLaunch {
    struct Landing: Sendable {
        let project: Repo
        let crosses: Bool
        let isLinked: Bool
    }

    func landing(
        for suggestion: WorkSuggestion, toward plan: WorkSuggestionDestination.Plan?, store: Store
    ) async -> Result<Landing, WorkSuggestionRefusal> {
        guard let plan else {
            return await repository(for: suggestion, store: store).map {
                Landing(project: $0, crosses: false, isLinked: false)
            }
        }
        do {
            let destination: WorkSuggestionDestination
            switch try await WorkSuggestionDestination.confirming(plan, for: suggestion, store: store) {
            case .failure(let refusal): return .failure(refusal)
            case .success(let confirmed): destination = confirmed
            }
            let project: Repo
            switch await home(of: suggestion, joining: destination) {
            case .failure(let refusal): return .failure(refusal)
            case .success(let found): project = found
            }
            guard project.profileID == plan.profileID, plan.projectID == nil || project.id == plan.projectID else {
                return .failure(WorkSuggestionRefusal(WorkSuggestionWording.destinationChanged))
            }
            return .success(Landing(
                project: try await Self.shown(project, store: store),
                crosses: destination.reach?.origin != nil,
                isLinked: plan.withMessages && destination.reach?.linksBothSides == true
            ))
        } catch {
            return .failure(WorkSuggestionRefusal("Unified Dev could not read its projects: \(error.readableMessage)"))
        }
    }

    private func home(
        of suggestion: WorkSuggestion, joining destination: WorkSuggestionDestination
    ) async -> Result<Repo, WorkSuggestionRefusal> {
        if case .folder(let path) = suggestion.target { return await admit(path) }
        guard let project = destination.project else {
            return .failure(WorkSuggestionRefusal(WorkSuggestionWording.destinationChanged))
        }
        return .success(project)
    }
}
