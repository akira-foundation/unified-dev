import Foundation

enum WorkspaceMessageComposer {
    static func compose(
        _ text: String,
        to target: Workspace,
        crossingTo destination: Profile?,
        originKnown: Bool = true,
        along link: WorkSuggestionLink.Route? = nil,
        notify: Bool,
        as identity: BridgeIdentity,
        store: Store
    ) async throws -> WorkspaceMessage {
        let sender = try await WorkspaceSayTool.Sender.resolve(identity, store: store)
        var heard: WorkspaceMessage?
        if let source = sender.workspace {
            heard = try await store.latestWorkspaceMessage(from: target.id, to: source.id)
        }
        var sendEnd = sender.end
        if destination != nil {
            sendEnd.profile = originKnown ? try await originName(of: identity, store: store) : Self.unknown
            sendEnd.suggestionID = link?.suggestionID
            sendEnd.profileID = originKnown ? try await BridgeProfileScope.profile(of: identity, store: store) : nil
        }
        let projectName = try await store.repo(id: target.repoID)?.name ?? ""
        let comesHome = try await noticeComesHome(crossingTo: destination, as: identity, store: store)
        return WorkspaceMessage(
            source: sendEnd,
            target: WorkspaceMessageEnd(
                workspaceID: target.id, workspace: target.name, project: projectName, profile: destination?.name
            ),
            replySessionID: link?.chat ?? heard?.source.sessionID,
            text: text,
            notifyWhenDone: notify && sendEnd.sessionID != nil && comesHome
        )
    }

    static func noticeComesHome(crossingTo destination: Profile?, as identity: BridgeIdentity, store: Store) async throws -> Bool {
        guard destination != nil, let own = try await BridgeProfileScope.profile(of: identity, store: store) else { return true }
        return await ProfileBridgeSwitch.isOn(profile: own, in: store)
    }

    static let noticeHeldBack = " notify_when_done was not set up: your own profile is not open to other profiles, so "
        + "nothing from them comes back into it, the notice included. The owner can open it in its settings."

    static let unknown = "unknown"

    private static func originName(of identity: BridgeIdentity, store: Store) async throws -> String {
        guard let id = try await BridgeProfileScope.profile(of: identity, store: store),
              let profile = try await store.profile(id: id)
        else { return unknown }
        return profile.name
    }
}
