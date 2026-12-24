import Foundation

extension Store {
    public struct SeededSideConversation: Sendable, Equatable {
        public var parent: Session
        public var child: Session
    }

    public func seededSideConversations(among sessions: [Session]) throws -> [SeededSideConversation] {
        try sessions.compactMap { child in
            guard let parentID = child.sideConversationParentID,
                  let parent = sessions.first(where: { $0.id == parentID }),
                  try setting(PreviewScenario.shownSideConversationKey(child.id)) == "1" else { return nil }
            return SeededSideConversation(parent: parent, child: child)
        }
    }
}
