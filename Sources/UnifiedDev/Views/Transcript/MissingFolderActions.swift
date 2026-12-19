import Core

struct MissingFolderActions {
    var recreate: () -> Void
    var archive: () -> Void

    @MainActor
    init?(transcript: TranscriptModel, app: AppModel) {
        guard let id = transcript.workspace?.id else { return nil }
        recreate = {
            Task {
                guard let workspace = app.workspaces.first(where: { $0.id == id }),
                      await app.recreateFolder(of: workspace) else { return }
                await transcript.retryPending()
            }
        }
        archive = {
            Task {
                guard let workspace = app.workspaces.first(where: { $0.id == id }),
                      !app.restoring.contains(id) else { return }
                await app.archive(workspace)
            }
        }
    }
}
