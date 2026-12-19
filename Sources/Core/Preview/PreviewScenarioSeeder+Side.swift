import Foundation

extension PreviewScenarioSeeder {
    func seedSide(_ side: PreviewScenario.Side?, of parent: Session) async throws {
        guard let side else { return }
        let store = manager.store
        let child = try await store.openSideConversation(parentID: parent.id)
        for line in side.texts() {
            _ = try await store.appendNext(
                sessionID: child.id, kind: Self.kind(of: line.speaker), payload: try Self.payload(line.text, from: line.speaker)
            )
        }
        try await store.acknowledgeSideConversationContext(sessionID: child.id)
        try await store.setSetting(PreviewScenario.shownSideConversationKey(child.id), "1")
    }
}
