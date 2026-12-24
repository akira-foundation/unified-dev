import Foundation

extension WorkspaceSayTool {
    func say(
        _ text: String, along given: String, request: MCPRequest, as identity: BridgeIdentity, store: Store
    ) async -> BridgeToolResult {
        let others = ["workspace", "project", BridgeProfileReach.argument]
        guard others.allSatisfy({ AgentStartTool.text(request.stringParam($0)) == nil }) else {
            return .failure(WorkspaceSayTrouble.suggestionAlone.sentence)
        }
        do {
            let route: WorkSuggestionLink.Route
            switch try await WorkSuggestionLink.route(given, as: identity, store: store) {
            case .failure(let trouble): return .failure(trouble.sentence)
            case .success(let found): route = found
            }
            if let source = identity.workspaceID {
                let now = Date()
                let recent = try await store.workspaceMessages(
                    from: source, to: route.target.id, since: now.addingTimeInterval(-WorkspaceSayThrottle.window)
                )
                if let trouble = WorkspaceSayThrottle.refusal(
                    sending: text, to: WorkSuggestionLink.farSide, recent: recent, now: now
                ) {
                    return .failure(trouble.sentence)
                }
            }
            let wantsNotice = WorkspaceDoneWatch.isRequested(request.param(WorkspaceDoneWatch.argument))
            let message = try await WorkspaceMessageComposer.compose(
                text, to: route.target, crossingTo: route.destination, along: route, notify: wantsNotice,
                as: identity, store: store
            )
            switch await deliver(message) {
            case .refused:
                return .failure(WorkspaceSayTrouble.appRefused(
                    "Unified Dev could not put it in that workspace's chat."
                ).sentence)
            case .sent(let sent):
                return .json(Self.linkedAnswer(sent, noticeRequested: wantsNotice))
            }
        } catch {
            return .failure(WorkspaceSayTrouble.unexplained(error.readableMessage).sentence)
        }
    }

    static func linkedAnswer(_ message: WorkspaceMessage, noticeRequested: Bool) -> JSONValue {
        .object([
            Key.state: .string(message.state.rawValue),
            Key.messageID: .string(message.id.rawValue),
            Key.notifyWhenDone: .bool(message.notifyWhenDone),
            Key.note: .string(
                "Sent along the suggestion. It starts a turn there, or waits for the one that is running, and the owner "
                    + "can cancel it until the agent there starts reading it. An answer lands in this chat if the "
                    + "owner allows it, so get on with your own work."
                    + noticeLine(for: message, requested: noticeRequested, crossing: true)
            ),
        ])
    }
}
