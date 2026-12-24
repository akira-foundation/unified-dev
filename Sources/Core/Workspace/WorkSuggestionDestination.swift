import Foundation

public struct WorkSuggestionDestination: Sendable, Hashable {
    public struct Plan: Sendable, Hashable {
        public let profileID: ProfileID
        public let projectID: RepoID?
        public let withMessages: Bool
    }

    public let profile: Profile
    public let project: Repo?
    public let choices: [Profile]
    public let reach: WorkSuggestionReach?

    public init(profile: Profile, project: Repo? = nil, choices: [Profile] = [], reach: WorkSuggestionReach? = nil) {
        self.profile = profile
        self.project = project
        self.choices = choices
        self.reach = reach
    }

    public var plan: Plan {
        Plan(profileID: profile.id, projectID: project?.id, withMessages: reach?.closed.isEmpty ?? true)
    }

    public static func of(
        _ suggestion: WorkSuggestion, chosen: ProfileID? = nil, active: ProfileID, store: Store
    ) async throws -> Self? {
        let profiles = try await store.profiles()
        guard profiles.count > 1 else { return nil }

        let project: Repo?
        switch suggestion.target {
        case .folder(let path): project = BridgeProjectLookup.project(atPath: path, in: try await store.repos())
        case .project(let id):
            guard let found = try await store.repo(id: id) else { return nil }
            project = found
        case .sameProject, .remote, .orchestrator: return nil
        }

        let source = try await store.workSuggestionSource(suggestion)
        guard let home = WorkSuggestionProfile.profile(admitting: source, active: active) else { return nil }
        let picked = chosen.flatMap { id in profiles.first { $0.id == id }?.id }
        let landing = project?.profileID ?? picked ?? home
        guard let profile = profiles.first(where: { $0.id == landing }) else { return nil }

        var reach: WorkSuggestionReach?
        if landing != home {
            let origin = source == .noWorkspace ? nil : profiles.first { $0.id == home }
            reach = try await .of(suggestion, from: origin, to: profile, store: store)
        }
        return Self(profile: profile, project: project, choices: project == nil ? profiles : [], reach: reach)
    }

    static func confirming(
        _ plan: Plan, for suggestion: WorkSuggestion, store: Store
    ) async throws -> Result<Self, WorkSuggestionRefusal> {
        guard try await store.profile(id: plan.profileID) != nil else {
            return .failure(WorkSuggestionRefusal(WorkSuggestionWording.profileGone))
        }
        let active = try await store.activeProfileID()
        guard let current = try await of(suggestion, chosen: plan.profileID, active: active, store: store),
              current.plan.profileID == plan.profileID, current.plan.projectID == plan.projectID
        else { return .failure(WorkSuggestionRefusal(WorkSuggestionWording.destinationChanged)) }
        guard !plan.withMessages || current.plan.withMessages else {
            return .failure(WorkSuggestionRefusal(WorkSuggestionWording.closedMeanwhile))
        }
        return .success(current)
    }
}
