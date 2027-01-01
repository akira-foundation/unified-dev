import Core

extension AppModel {
    var unsavedText: UnsavedText.Reading {
        { [weak self] worktree in await self?.unsavedFiles(in: worktree) ?? [] }
    }

    private func unsavedFiles(in worktree: String) -> [String] {
        let comments = workspaceModels.values.filter { $0.workspace.path == worktree }.flatMap { model in
            ReviewCommentDiscard.files(
                drafts: model.reviewText.drafts, rewrites: model.reviewText.edits, comments: model.reviewComments
            )
        }
        return UnsavedText.files(among: FileRevert.unsavedPaths(), commentsOn: comments, in: worktree)
    }
}
