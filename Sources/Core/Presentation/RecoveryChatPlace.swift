public enum RecoveryChatPlace: Sendable, Equatable {
    case tab(Session)
    case subagent(Session)
    case side(Session, of: Session)
    case nowhere

    public static func of(_ chat: SessionID, in sessions: [Session]) -> RecoveryChatPlace {
        guard let session = sessions.first(where: { $0.id == chat }) else { return .nowhere }
        guard let parentID = session.sideConversationParentID else {
            return session.parentSessionID == nil ? .tab(session) : .subagent(session)
        }
        guard let parent = sessions.first(where: { $0.id == parentID }) else { return .nowhere }
        return .side(session, of: parent)
    }
}
