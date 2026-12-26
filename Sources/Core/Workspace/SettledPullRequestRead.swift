import Foundation

public enum SettledPullRequestRead {
    public static func merge(
        of workspace: Workspace, store: Store,
        read: @Sendable (Int, Workspace) async -> PullRequest?
    ) async -> WorkspacePullRequestRecord.Merge? {
        guard let number = try? await store.pullRequestRecord(workspaceID: workspace.id).settledOwn,
              let pullRequest = await read(number, workspace) else { return nil }
        return try? await store.updatePullRequestRecord(workspaceID: workspace.id) {
            $0.settleOwn(as: pullRequest, workspaceBranch: workspace.branch)
        }
    }
}
