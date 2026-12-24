import Foundation

public struct WorkSuggestionReach: Sendable, Hashable {
    public enum Obstacle: Sendable, Hashable {
        case mode(PermissionMode)
        case agent(AgentKind)
    }

    public let origin: Profile?
    public let destination: Profile
    public let originIsOpen: Bool
    public let destinationIsOpen: Bool
    public let obstacle: Obstacle?
    public let chatLeadsProject: Bool

    public init(
        origin: Profile?,
        destination: Profile,
        originIsOpen: Bool,
        destinationIsOpen: Bool,
        obstacle: Obstacle? = nil,
        chatLeadsProject: Bool = false
    ) {
        self.origin = origin
        self.destination = destination
        self.originIsOpen = originIsOpen
        self.destinationIsOpen = destinationIsOpen
        self.obstacle = obstacle
        self.chatLeadsProject = chatLeadsProject
    }

    public var closed: [Profile] {
        var profiles = destinationIsOpen ? [] : [destination]
        if let origin, !originIsOpen { profiles.append(origin) }
        return profiles
    }

    public var linksBothSides: Bool { origin != nil && closed.isEmpty }

    static func of(
        _ suggestion: WorkSuggestion, from origin: Profile?, to destination: Profile, store: Store
    ) async throws -> Self {
        let chat = try await store.session(id: suggestion.sessionID)
        let isTopLevel = chat?.parentSessionID == nil
        var leads = false
        if let workspaceID = suggestion.workspaceID, isTopLevel {
            leads = try await store.workspace(id: workspaceID)?.isOrchestrator ?? false
        }
        var originIsOpen = false
        if let origin { originIsOpen = await ProfileBridgeSwitch.isOn(profile: origin.id, in: store) }
        return Self(
            origin: origin,
            destination: destination,
            originIsOpen: originIsOpen,
            destinationIsOpen: await ProfileBridgeSwitch.isOn(profile: destination.id, in: store),
            obstacle: chat.flatMap(obstacle),
            chatLeadsProject: leads
        )
    }

    static func obstacle(of chat: Session) -> Obstacle? {
        guard chat.agentKind == .claudeCode else { return .agent(chat.agentKind) }
        return BridgeProfileReach.asksTheOwner(chat.permissionMode) ? nil : .mode(chat.permissionMode)
    }
}
