import Foundation
import Core

extension WorkspaceModel {
    func readPullRequestProvenance(number: Int) async -> PullRequestProvenance? {
        guard let store else { return nil }
        return try? await PullRequestProvenance.read(pullRequestNumber: number, workspace: workspace, store: store)
    }
}
