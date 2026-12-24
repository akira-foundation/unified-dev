import Foundation

public enum WorkSuggestionLink {
    static let argument = "suggestion"
    public static let unnamedDestination = "To a workspace in another profile"
    static let farSide = "The workspace linked by a suggestion"

    static let schemaProperty: JSONValue = .object([
        "type": .string("string"),
        "description": .string(
            "Instead of workspace, project and profile: the id of a work suggestion, to write to the workspace the "
                + "owner started from it, or from there back to the chat that suggested it. It works only while the "
                + "owner keeps the two linked, from a chat on Claude Code launched in Accept edits, and the owner "
                + "approves every such message."
        ),
    ])

    struct Route: Sendable {
        let suggestionID: WorkSuggestionID
        let target: Workspace
        let chat: SessionID?
        let destination: Profile?
    }

    static func route(
        _ given: String, as identity: BridgeIdentity, store: Store
    ) async throws -> Result<Route, WorkspaceSayTrouble> {
        if let held = try await BridgeProfileReachRefusal.ownSide(identity, store: store) {
            return .failure(.appRefused(held.sentence))
        }
        guard identity.role == .workspace, let sessionID = identity.sessionID, let workspaceID = identity.workspaceID,
              let suggestion = try await store.workSuggestion(id: WorkSuggestionID(given)),
              let caller = try await store.session(id: sessionID), caller.parentSessionID == nil,
              let (targetID, chat) = farEnd(of: suggestion, from: sessionID, in: workspaceID)
        else { return .failure(.suggestionUnreachable) }
        if let chat, try await store.session(id: chat)?.archivedAt != nil { return .failure(.suggestionUnreachable) }

        guard let target = try await store.workspace(id: targetID), target.state == .active,
              let own = try await BridgeProfileScope.profile(of: identity, store: store),
              let project = try await store.repo(id: target.repoID),
              let profile = try await store.profile(id: project.profileID)
        else { return .failure(.suggestionUnreachable) }
        guard profile.id != own else {
            return .success(Route(suggestionID: suggestion.id, target: target, chat: chat, destination: nil))
        }
        guard await ProfileBridgeSwitch.isOn(profile: profile.id, in: store) else {
            return .failure(.suggestionUnreachable)
        }
        return .success(Route(suggestionID: suggestion.id, target: target, chat: chat, destination: profile))
    }

    private static func farEnd(
        of suggestion: WorkSuggestion, from sessionID: SessionID, in workspaceID: WorkspaceID?
    ) -> (workspaceID: WorkspaceID, chat: SessionID?)? {
        guard suggestion.isLinked, case .startedWorkspace(let startedID, _) = suggestion.state,
              let sourceID = suggestion.workspaceID
        else { return nil }
        if sessionID == suggestion.sessionID { return (startedID, nil) }
        return workspaceID == startedID ? (sourceID, suggestion.sessionID) : nil
    }

    public static func carries(toolName: String, input: JSONValue) -> Bool {
        toolName == BridgeToolApproval.toolPrefix + WorkspaceSayTool.name
            && AgentStartTool.text(input[argument]?.stringValue) != nil
    }

    public static func approvalLine(
        for toolName: String, input: JSONValue, from sessionID: SessionID, store: Store
    ) async -> String? {
        guard carries(toolName: toolName, input: input),
              let given = AgentStartTool.text(input[argument]?.stringValue),
              let caller = try? await store.session(id: sessionID),
              let suggestion = try? await store.workSuggestion(id: WorkSuggestionID(given)),
              let (targetID, _) = farEnd(of: suggestion, from: caller.id, in: caller.workspaceID),
              let target = try? await store.workspace(id: targetID),
              let project = try? await store.repo(id: target.repoID),
              let profile = try? await store.profile(id: project.profileID)
        else { return nil }
        return "To \(WorkspaceMessage.oneLine(target.name)) in \(WorkspaceMessage.oneLine(project.name)), in the profile "
            + "\(WorkspaceMessage.oneLine(profile.name))"
    }
}
