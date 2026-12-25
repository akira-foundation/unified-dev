import Core

#if DEBUG
extension ArchiveFailureProbe {
    static func checkDraftsWhileLoading(in model: WorkspaceModel, store: Store) async throws -> [String] {
        let typed = "Typed while the chat loads"
        let older = "An older draft"
        var failures: [String] = []
        for stored in ["", older] {
            let chat = try await store.upsert(Session(workspaceID: model.workspace.id, title: "Loading chat"))
            try await store.saveDraft(sessionID: chat.id, body: stored)
            let transcript = model.transcript(for: chat)
            transcript.draft = typed
            await transcript.load()
            let saved = try await store.draft(sessionID: chat.id)
            if !transcript.draft.contains(typed) {
                failures.append("loading a chat over the stored draft \"\(stored)\" left \"\(transcript.draft)\"")
            }
            if !transcript.draft.contains(stored) || !saved.contains(stored) {
                failures.append("loading a chat dropped its stored draft, which now reads \"\(saved)\"")
            }
        }

        let chat = try await store.upsert(Session(workspaceID: model.workspace.id, title: "Left early"))
        try await store.saveDraft(sessionID: chat.id, body: older)
        let transcript = model.transcript(for: chat)
        await transcript.saveDraft()
        await transcript.load()
        if transcript.draft != older { failures.append("leaving a chat before it loaded erased its stored draft") }
        return failures
    }
}
#endif
