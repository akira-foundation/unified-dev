import Foundation
import Core

extension AppModel {
    func archiveBlockers(of id: WorkspaceID) -> [Int] { pullRequestRecords[id]?.open ?? [] }

    func archiveRefusal(of id: WorkspaceID) -> String? {
        let blockers = archiveBlockers(of: id)
        return blockers.isEmpty ? nil : OpenPullRequestStanding.open(blockers).refusal
    }

    func openPullRequestMark(of id: WorkspaceID, current: PullRequest?) -> OpenPullRequestMark? {
        guard let record = pullRequestRecords[id] else { return nil }
        return OpenPullRequestMark(
            open: record.open, isWaitingToArchive: record.isWaitingToArchive, current: current
        )
    }

    func checkOpenPullRequests(of workspace: Workspace) async -> OpenPullRequestStanding {
        guard let store else { return .unchecked }
        let standing = await OpenPullRequestGate.check(workspace, store: store)
        await readPullRequestRecord(of: workspace.id)
        return standing
    }

    func readPullRequestRecord(of id: WorkspaceID) async {
        guard let store, let read = try? await store.pullRequestRecord(workspaceID: id) else { return }
        let record = read.isEmpty ? nil : read
        if pullRequestRecords[id] != record { pullRequestRecords[id] = record }
    }

    func readPullRequestRecords() async {
        for workspace in workspaces { await readPullRequestRecord(of: workspace.id) }
    }

    func noteForOpenPullRequests(_ pullRequest: PullRequest, of workspace: Workspace) {
        openPullRequestSchedule.note(
            pullRequest, of: workspace.id, in: workspace.repoID, open: archiveBlockers(of: workspace.id)
        )
    }

    func askDueOpenPullRequests() async {
        let rows = workspaces.filter { !isArchiving($0.id) }.map { workspace in
            OpenPullRequestPollSchedule.Row(
                repo: workspace.repoID,
                isWorthAsking: workspace.hasDiff || workspace.pullRequestNumber != nil,
                isHeld: pullRequestRecords[workspace.id] != nil
            )
        }
        guard let store, let due = openPullRequestSchedule.due(rows: rows, now: Date()),
              let repo = repos.first(where: { $0.id == due }) else { return }
        let asked = workspaces.filter { $0.repoID == due && !isArchiving($0.id) }
        _ = await OpenPullRequestGate.check(asked, repoPath: repo.path, store: store, maxAge: .zero)
        for workspace in asked {
            await settleOwnPullRequest(of: workspace, repo: repo, store: store)
            await readPullRequestRecord(of: workspace.id)
            guard pullRequestRecords[workspace.id]?.isWaitingToArchive == true else { continue }
            Task { await archiveOnceSettled(workspace, announces: false) }
        }
    }

    private func settleOwnPullRequest(of workspace: Workspace, repo: Repo, store: Store) async {
        guard !mergeArchiveWaits.ids.contains(workspace.id),
              let merge = await SettledPullRequestRead.merge(of: workspace, store: store, read: Self.readSettled),
              SettingsLoader.load(repo: repo.path).archiveOnMerge else { return }
        await archiveOnMerge(workspace, merge: merge)
    }

    private static let readSettled: @Sendable (Int, Workspace) async -> PullRequest? = { number, workspace in
        try? await ForgePullRequests.pullRequest(number: number, in: workspace.path)
    }
}
