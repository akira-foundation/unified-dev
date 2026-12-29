import Core

extension AppModel {
    private var commandedID: WorkspaceID? {
        ArchiveNavigation.commanded(by: selection, archiving: archivingWorkspaceIDs)
    }

    var commandedWorkspace: Workspace? { commandedID == nil ? nil : selectedWorkspace }

    var commandedModel: WorkspaceModel? { commandedID.flatMap(existingModel(for:)) }
}
