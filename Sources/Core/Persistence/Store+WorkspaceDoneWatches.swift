import Foundation

extension Store {
    public func watchFirstTurn(of started: StartedWorkspaceSummary, for watcher: SessionID) throws {
        let chat = try sessions(workspaceID: started.workspaceID).first { $0.parentSessionID == nil }
        try addWorkspaceDoneWatch(WorkspaceDoneWatch(
            cause: .start,
            watcherSessionID: watcher,
            target: WorkspaceMessageEnd(
                workspaceID: started.workspaceID,
                workspace: started.name,
                sessionID: chat?.id,
                chat: chat?.title ?? ""
            )
        ))
    }

    public func settleWorkspaceDoneWatches(
        on workspaceID: WorkspaceID,
        ending: WorkspaceTurnEnding,
        in sessionID: SessionID?,
        isSubagentChat: Bool,
        at date: Date = Date()
    ) throws -> [Session] {
        var told: [Session] = []
        for stored in try unspentWorkspaceDoneWatches(targetWorkspaceID: workspaceID) {
            var watch = stored
            watch.target.profile = try crossedProfileName(of: workspaceID, from: watch.watcherSessionID)
            if watch.target.profile != nil {
                watch.target.suggestionID = try linkedSuggestion(of: watch.watcherSessionID, with: workspaceID)
            }
            switch watch.verdict(on: ending, in: sessionID, isSubagentChat: isSubagentChat) {
            case .ignore:
                continue
            case .discard:
                try claimWorkspaceDoneWatch(id: watch.id, at: date)
            case .notify(let notice):
                guard try claimWorkspaceDoneWatch(id: watch.id, at: date),
                      let chat = try liveWatcher(watch.watcherSessionID)
                else { continue }
                try enqueueDelivery(Delivery(
                    targetSessionID: chat.id, sourceWorkspaceID: workspaceID, kind: .report, crew: notice
                ))
                told.append(chat)
            }
        }
        return told
    }

    public func crossedProfileName(of target: WorkspaceID, from watcher: SessionID) throws -> String? {
        guard let targetRow = try workspace(id: target),
              let targetRepo = try repo(id: targetRow.repoID),
              let chat = try session(id: watcher),
              let workspaceID = chat.workspaceID,
              let watcherRow = try workspace(id: workspaceID),
              let watcherRepo = try repo(id: watcherRow.repoID),
              targetRepo.profileID != watcherRepo.profileID
        else { return nil }
        return try profile(id: targetRepo.profileID)?.name ?? ""
    }

    public func startedOutsideItsProfile(_ suggestion: WorkSuggestion) throws -> Bool {
        guard case .startedWorkspace(let startedID, _) = suggestion.state else { return false }
        guard case .workspace(let home) = try workSuggestionSource(suggestion) else { return false }
        guard let home, let started = try workspace(id: startedID), let project = try repo(id: started.repoID)
        else { return true }
        return project.profileID != home
    }

    private func liveWatcher(_ id: SessionID) throws -> Session? {
        guard let chat = try session(id: id), chat.archivedAt == nil,
              let workspaceID = chat.workspaceID,
              let workspace = try workspace(id: workspaceID), workspace.state != .archived
        else { return nil }
        return chat
    }
}
