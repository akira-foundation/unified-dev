import Foundation

public enum OpenPullRequestGate {
    public static let maxAge = Duration.seconds(2)

    public static func check(
        _ workspace: Workspace, store: Store, maxAge: Duration = OpenPullRequestGate.maxAge
    ) async -> OpenPullRequestStanding {
        guard let repo = try? await store.repo(id: workspace.repoID) else { return .unchecked }
        return await check([workspace], repoPath: repo.path, store: store, maxAge: maxAge)[workspace.id] ?? .unchecked
    }

    public static func check(
        _ workspaces: [Workspace], repoPath: String, store: Store, maxAge: Duration
    ) async -> [WorkspaceID: OpenPullRequestStanding] {
        let read = await OpenPullRequestsRead.read(repoPath: repoPath, maxAge: maxAge)
        var standings: [WorkspaceID: OpenPullRequestStanding] = [:]
        for workspace in workspaces {
            standings[workspace.id] = await standing(of: workspace, read: read, repoPath: repoPath, store: store)
        }
        return standings
    }

    private static func standing(
        of workspace: Workspace, read: OpenPullRequestsRead, repoPath: String, store: Store
    ) async -> OpenPullRequestStanding {
        guard let known = try? await store.pullRequestRecord(workspaceID: workspace.id) else { return .unchecked }
        if read == .noRemote, !known.isEmpty {
            _ = try? await store.updatePullRequestRecord(workspaceID: workspace.id) { $0.forgetForge() }
        }
        guard case .open(let open, let ownForks) = read else {
            return .resolve(read, open: [], lastSeenOpen: known.open)
        }
        guard let found = await WorktreePullRequests.opened(
            open, by: workspace, repoPath: repoPath, ownForks: ownForks
        ) else {
            return .resolve(.unavailable, open: [], lastSeenOpen: known.open)
        }
        let mine = Set(found.map(\.number)).union(known.open)
        let held = open.filter { mine.contains($0.number) && $0.number != known.merge?.number }
        _ = try? await store.updatePullRequestRecord(workspaceID: workspace.id) {
            $0.adopt(held, ownBranch: workspace.branch)
        }
        return .resolve(read, open: held.map(\.number).sorted(), lastSeenOpen: known.open)
    }
}
