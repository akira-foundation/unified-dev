import Core

extension AppModel {
    func openRecoveryChat(_ chat: SessionID, in model: WorkspaceModel) async {
        await model.reloadSessions()
        switch RecoveryChatPlace.of(chat, in: model.sessions) {
        case .tab(let session), .subagent(let session):
            showRecoveryChat(session, in: model)
        case .side(let session, let parent):
            guard await model.restoreSideConversation(session, of: parent.id) else {
                return await reopenRecoveryChat(chat, in: model)
            }
            showRecoveryChat(parent, in: model)
            model.showSideConversation(of: model.transcript(for: parent))
        case .nowhere:
            await reopenRecoveryChat(chat, in: model)
        }
    }

    private func showRecoveryChat(_ session: Session, in model: WorkspaceModel) {
        guard session.parentSessionID == nil else {
            selection = .crew(model.workspace.id, session.id)
            return
        }
        selection = .workspace(model.workspace.id)
        WorkspaceTabsStore.shared.reveal(.chat(session.id), in: model)
    }

    private func reopenRecoveryChat(_ chat: SessionID, in model: WorkspaceModel) async {
        guard let store else { return }
        do {
            guard let session = try await store.reopenRewoundChat(sessionID: chat) else {
                HistoryWorkspaceGate.shared.settle(model.workspace.id)
                model.resumeChats(HistoryWorkspaceGate.shared.releaseWaiting(in: model.workspace.id))
                return
            }
            await model.reloadSessions()
            showRecoveryChat(session, in: model)
        } catch {
            notice = Notice(message: "Could not open the recovery chat: \(error.readableMessage)", tone: .error)
        }
    }
}

extension WorkspaceModel {
    func resumeChats(_ waiting: [SessionID]) {
        for sessionID in waiting {
            guard let chat = existingTranscript(for: sessionID) else { continue }
            Task { await chat.drain() }
        }
        Task { await wakeQueuedCanvasComments() }
    }
}
