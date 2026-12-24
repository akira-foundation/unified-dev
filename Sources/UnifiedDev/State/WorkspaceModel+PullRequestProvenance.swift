import Foundation
import Core

extension WorkspaceModel {
    func readPullRequestProvenance(
        of pullRequest: PullRequest, after ledger: TranscriptToolLedger
    ) async -> PullRequestProvenance.Reading? {
        guard let store else { return nil }
        return try? await PullRequestProvenance.read(
            pullRequest: pullRequest, workspace: workspace, store: store, after: ledger
        )
    }
}
