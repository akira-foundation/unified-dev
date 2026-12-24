import Foundation

extension WorkSuggestionCard.Context {
    public static func of(
        _ suggestion: WorkSuggestion,
        workspaces: [Workspace],
        repos: [Repo],
        chatIsSubagent: Bool,
        question: RepositorySetupQuestion? = nil,
        destination: WorkSuggestionDestination? = nil,
        profiles: [Profile] = []
    ) -> Self {
        let workspace = suggestion.workspaceID.flatMap { id in workspaces.first { $0.id == id } }
        let project = WorkSuggestionCard.project(of: suggestion, workspaces: workspaces, repos: repos)
        let name = switch suggestion.target {
        case .sameProject: project?.name ?? "this project"
        case .project: project?.name ?? "a project no longer in Unified Dev"
        case .folder(let path): URL(fileURLWithPath: path).lastPathComponent
        case .remote(let slug): slug
        case .orchestrator: project?.name ?? "a project no longer in Unified Dev"
        }
        return Self(
            projectName: name,
            workspaceName: workspace?.name,
            projectIsHidden: project?.hidden ?? false,
            chatIsSubagent: chatIsSubagent,
            workspaceWasStartedByAnAgent: workspace?.origin.isAgentSpawned ?? false,
            projectIsInUnifiedDev: project != nil,
            question: question,
            destination: destination,
            startedInProfile: startedInProfile(suggestion, workspaces: workspaces, repos: repos, profiles: profiles)
        )
    }

    private static func startedInProfile(
        _ suggestion: WorkSuggestion, workspaces: [Workspace], repos: [Repo], profiles: [Profile]
    ) -> String? {
        guard case .startedWorkspace(let startedID, _) = suggestion.state,
              let landed = profileID(of: startedID, workspaces: workspaces, repos: repos),
              let home = suggestion.workspaceID.flatMap({ profileID(of: $0, workspaces: workspaces, repos: repos) }),
              landed != home
        else { return nil }
        return profiles.first { $0.id == landed }?.name
    }

    private static func profileID(of id: WorkspaceID, workspaces: [Workspace], repos: [Repo]) -> ProfileID? {
        guard let repoID = workspaces.first(where: { $0.id == id })?.repoID else { return nil }
        return repos.first { $0.id == repoID }?.profileID
    }
}

extension WorkSuggestionCard {
    public static func project(of suggestion: WorkSuggestion, workspaces: [Workspace], repos: [Repo]) -> Repo? {
        let repoID: RepoID? = switch suggestion.target {
        case .sameProject: suggestion.workspaceID.flatMap { id in workspaces.first { $0.id == id }?.repoID }
        case .project(let id), .orchestrator(let id): id
        case .folder, .remote: nil
        }
        guard let repoID else { return nil }
        return repos.first { $0.id == repoID }
    }

    public static func draftProject(for suggestion: WorkSuggestion, workspaces: [Workspace], repos: [Repo]) -> Repo? {
        guard opensAsDraft(suggestion) else { return nil }
        return project(of: suggestion, workspaces: workspaces, repos: repos)
    }
}
