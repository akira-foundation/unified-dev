import Foundation

public enum WorkspaceArchiveOutcome: Sendable, Equatable {
    case archived
    case requested
    case refused(String)
}

public struct WorkspaceArchiveOrder: Sendable, Hashable {
    public let workspace: Workspace
    public let afterTurnOf: SessionID?

    public init(workspace: Workspace, afterTurnOf: SessionID?) {
        self.workspace = workspace
        self.afterTurnOf = afterTurnOf
    }
}

public typealias WorkspaceArchiving = @Sendable (WorkspaceArchiveOrder) async -> WorkspaceArchiveOutcome

public struct WorkspaceArchiveTool: BridgeToolHandling {
    private let unsavedText: UnsavedText.Reading
    private let archive: WorkspaceArchiving

    public init(
        unsavedText: @escaping UnsavedText.Reading = UnsavedText.nothingOpen,
        _ archive: @escaping WorkspaceArchiving
    ) {
        self.unsavedText = unsavedText
        self.archive = archive
    }

    public let roles: Set<BridgeRole> = [.owner, .workspace]

    public let tool = BridgeTool(
        name: "workspace_archive",
        description: """
            Archive a workspace that is finished with. This removes the worktree and closes its \
            terminals and dev servers. Its branch, notes and chat history are kept, and the \
            workspace moves to Archived.

            If you are working in a workspace, pass nothing to archive your own. You are still \
            running, so the worktree cannot go yet. The call is a request: Unified Dev checks again \
            once your turn has ended and archives then. Say everything you have to say in this same \
            turn, because there will not be another one, and do not report the workspace as \
            archived. Only ask when the work is done and the owner, or the workspace that started \
            yours, has said the workspace can go.

            To archive a workspace you started with workspace_start, pass 'id' with the id \
            workspace_start reported. Only a workspace you started can be named; any other is \
            refused. It is archived at once if its agent has finished, so call it after that \
            workspace has reported back, not while it is still working.

            From a client of the owner's own, pass 'id' with the exact workspace id from \
            workspace_list. Only call after the owner has asked for that workspace to be archived.

            The normal archive script runs if the project has one. Another agent running, queued \
            messages, uncommitted changes, text typed in the editor, the diff or a review comment and not saved, \
            local files that would be lost, a pull request opened from the workspace that is still open, or a failed safety check refuses the call. There is no force option and no way to delete the branch. \
            Explain a refusal and let the owner resolve it or archive manually in Unified Dev. Do not \
            discard files just to make this tool succeed. An already archived workspace is a no-op.
            """,
        inputSchema: .object([
            "type": .string("object"),
            "properties": .object([
                "id": .object([
                    "type": .string("string"),
                    "description": .string(
                        "The exact workspace id. From the owner's own client, any id "
                            + "workspace_list returns. From an agent working in a workspace, only "
                            + "the id of a workspace it started with workspace_start; leave it out "
                            + "to archive your own."
                    ),
                ]),
            ]),
            "additionalProperties": .bool(false),
        ])
    )

    public func call(
        _ request: MCPRequest, as identity: BridgeIdentity, store: Store
    ) async -> BridgeToolResult {
        let workspace: Workspace
        let asking: SessionID?
        switch await find(request, as: identity, store: store) {
        case .refused(let sentence): return .failure(sentence)
        case .found(let found, let session): (workspace, asking) = (found, session)
        }

        if workspace.state == .archived {
            return BridgeToolResult(text: "'\(workspace.name)' is already archived. Nothing changed.")
        }
        if let objection = await WorkspaceArchiveSafety.objection(
            to: workspace, excusing: asking, store: store
        ) {
            return .failure(objection)
        }
        if let refusal = UnsavedText.refusal(await unsavedText(workspace.path)) {
            return .failure("The archive request was refused. \(refusal)")
        }
        if let refusal = await OpenPullRequestGate.check(workspace, store: store).unattendedRefusal {
            return .failure("The archive request was refused. \(refusal)")
        }

        switch await archive(WorkspaceArchiveOrder(workspace: workspace, afterTurnOf: asking)) {
        case .archived:
            return BridgeToolResult(text: "Archived '\(workspace.name)'. Its branch, notes and chat history were kept.")
        case .requested:
            return BridgeToolResult(text: """
                Archiving '\(workspace.name)' is requested, not done. Nothing has been removed and \
                you are still in the worktree. Unified Dev checks again when this turn ends, and \
                archives then if no agent is running here and nothing is queued; if it refuses, \
                the workspace stays and the owner is told why. This is your last turn in this \
                workspace, so finish what you were saying now, and do not report it as archived.
                """)
        case .refused(let reason):
            return .failure("The archive request was refused. \(reason)")
        }
    }

    private enum Subject {
        case found(Workspace, SessionID?)
        case refused(String)
    }

    private func find(
        _ request: MCPRequest, as identity: BridgeIdentity, store: Store
    ) async -> Subject {
        guard roles.contains(identity.role) else {
            return .refused(
                "Only the owner's own client, or the agent working in a workspace, can archive one."
            )
        }

        var arguments: [String: JSONValue] = [:]
        if case .object(let object)? = request.params { arguments = object }

        guard identity.role == .owner else {
            guard let workspaceID = identity.workspaceID, let sessionID = identity.sessionID else {
                return .refused(BridgeWorkspaceScope.refusal(tool: "workspace_archive", doing: "archives"))
            }
            guard arguments.isEmpty else {
                return await started(request, arguments: arguments, as: identity, by: workspaceID, store: store)
            }
            do {
                guard let own = try await store.workspace(id: workspaceID) else {
                    return .refused("That workspace is no longer in Unified Dev, so there is nothing to archive.")
                }
                return .found(own, sessionID)
            } catch {
                return .refused("Unified Dev could not read this workspace. Nothing was archived; try again shortly.")
            }
        }

        guard Set(arguments.keys) == ["id"],
              let rawID = request.stringParam("id")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawID.isEmpty else {
            return .refused("Pass only 'id', using the exact workspace id from workspace_list. There is no force option.")
        }
        do {
            guard let found = try await BridgeProfileScope.workspace(
                id: WorkspaceID(rawID), for: identity, store: store
            ) else {
                return .refused("No workspace has that id. Call workspace_list and use the id it reports.")
            }
            return .found(found, nil)
        } catch {
            return .refused("Unified Dev could not read this workspace. Nothing was archived; try again shortly.")
        }
    }

    private func started(
        _ request: MCPRequest, arguments: [String: JSONValue], as identity: BridgeIdentity,
        by caller: WorkspaceID, store: Store
    ) async -> Subject {
        guard Set(arguments.keys) == ["id"],
              let rawID = request.stringParam("id")?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawID.isEmpty else {
            return .refused("""
                workspace_archive takes nothing, to archive the workspace you are in, or only 'id', \
                with the id workspace_start reported for a workspace you started. There is no force \
                option and no way to delete the branch.
                """)
        }
        let notStarted = """
            workspace_archive can archive the workspace you are in, or one you started with \
            workspace_start, named by the exact id workspace_start reported, and '\(rawID)' is not \
            one of those ids. A name will not do here. Leave 'id' out to archive your own, and ask \
            the owner about any other workspace.
            """
        do {
            guard let found = try await BridgeProfileScope.workspace(
                id: WorkspaceID(rawID), for: identity, store: store
            ) else {
                return .refused(notStarted)
            }
            guard found.id != caller else {
                return .refused("""
                    That is the workspace you are in. Leave 'id' out to archive your own, which \
                    Unified Dev does once your turn has ended.
                    """)
            }
            guard found.origin.parentWorkspaceID == caller else { return .refused(notStarted) }
            return .found(found, nil)
        } catch {
            return .refused("Unified Dev could not read that workspace. Nothing was archived; try again shortly.")
        }
    }
}
