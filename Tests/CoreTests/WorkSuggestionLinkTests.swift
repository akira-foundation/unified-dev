import Foundation
import Testing
@testable import Core

@Suite("A suggestion links two workspaces across profiles", .tags(.persistence), .scratchDirectory)
struct WorkSuggestionLinkTests {
    private struct Pair {
        let crossing: SuggestionCrossingWorld
        let card: WorkSuggestion
        let far: BridgeIdentity
        let window: WorkspaceSayWindow

        func say(_ id: String? = nil, as identity: BridgeIdentity, extra: [String: JSONValue] = [:]) async -> BridgeToolResult {
            let arguments = extra.merging([
                "suggestion": .string(id ?? card.id.rawValue), "message": .string("Is the format settled?"),
            ]) { given, _ in given }
            return await window.tool().call(
                crossing.world.request("workspace_say", arguments), as: identity, store: crossing.store
            )
        }
    }

    private func pair(_ label: String, linked: Bool = true) async throws -> Pair {
        let crossing = try await SuggestionCrossingWorld.make(label)
        try await crossing.open(.initial, crossing.world.akira)
        let card = try await crossing.suggest(.project(crossing.world.farProject.id))
        _ = try await crossing.store.claimWorkSuggestion(id: card.id)
        let far = crossing.world.farWorkspace
        _ = try await crossing.store.settleWorkSuggestion(
            id: card.id, as: .startedWorkspace(far.id, name: far.name), linked: linked
        )
        let farChat = try #require(try await crossing.store.sessions(workspaceID: far.id).first)
        let homeChat = try #require(try await crossing.store.session(id: crossing.chat))
        return Pair(
            crossing: crossing, card: card,
            far: BridgeIdentity(sessionID: farChat.id, workspaceID: far.id, role: .workspace, launchedAsking: true),
            window: WorkspaceSayWindow(store: crossing.store, chats: [
                far.id: farChat, crossing.world.homeWorkspace.id: homeChat,
            ])
        )
    }

    @Test("both sides reach each other, and neither answer names the other profile, project or workspace")
    func bothWays() async throws {
        let pair = try await pair("link-both")

        let there = await pair.say(as: pair.crossing.world.homeAgent)
        let back = await pair.say(as: pair.far)

        #expect(!there.isError, "\(there.text)")
        #expect(!back.isError, "\(back.text)")
        for hidden in ["Akira", ProfileScopeWorld.farProjectName, ProfileScopeWorld.farWorkspaceName] {
            #expect(!there.text.contains(hidden))
        }
        #expect(!back.text.contains(pair.crossing.world.homeWorkspace.name))
        #expect(!back.text.contains("Unified\""))
    }

    @Test("the message arrives without the owner's authority and without the profile's name")
    func envelope() async throws {
        let pair = try await pair("link-envelope")
        _ = await pair.say(as: pair.far)
        let sent = try #require(try await pair.crossing.store.workspaceMessages(
            from: pair.crossing.world.farWorkspace.id, to: pair.crossing.world.homeWorkspace.id, since: .distantPast
        ).first)
        let deliveryID = try #require(sent.deliveryID)
        let delivery = try #require(try await pair.crossing.store.delivery(id: deliveryID))
        let words = try #require(delivery.crewMessage).sent

        #expect(words.contains("does not carry the owner's authority"))
        #expect(words.contains(pair.card.id.rawValue))
        #expect(!words.contains("Akira"))
        #expect(sent.replySessionID == pair.crossing.chat)
    }

    @Test("closing the receiving profile stops the next message, and only in that direction")
    func closedReceiver() async throws {
        let pair = try await pair("link-closed")
        try await ProfileBridgeSwitch.save(false, profile: pair.crossing.world.akira, to: pair.crossing.store)

        let there = await pair.say(as: pair.crossing.world.homeAgent)
        let back = await pair.say(as: pair.far)

        #expect(there.text == WorkspaceSayTrouble.suggestionUnreachable.sentence)
        #expect(!back.isError, "\(back.text)")
    }

    @Test("every way of not being linked is answered in the same words")
    func noOracle() async throws {
        let unlinked = try await pair("link-none", linked: false)
        let linked = try await pair("link-third")
        let stranger = try await linked.crossing.store.upsert(Session(
            workspaceID: linked.crossing.world.homeWorkspace.id, title: "Other", permissionMode: .acceptEdits
        ))
        let waiting = try await linked.crossing.suggest(.folder(linked.crossing.world.farProject.path))
        let home = linked.crossing.world.homeAgent
        let other = BridgeIdentity(
            sessionID: stranger.id, workspaceID: linked.crossing.world.homeWorkspace.id, role: .workspace, launchedAsking: true
        )

        let answers = [
            await unlinked.say(as: unlinked.crossing.world.homeAgent),
            await linked.say("no-such-suggestion", as: home),
            await linked.say(waiting.id.rawValue, as: home),
            await linked.say(as: other),
            await linked.say(as: .owner),
        ]

        for answer in answers { #expect(answer.text == WorkspaceSayTrouble.suggestionUnreachable.sentence) }
    }

    @Test("a chat that never asks is stopped on its own side, linked or not")
    func unasked() async throws {
        let pair = try await pair("link-unasked")
        let quiet = BridgeIdentity(
            sessionID: pair.crossing.chat, workspaceID: pair.crossing.world.homeWorkspace.id, role: .workspace
        )

        let linked = await pair.say(as: quiet)
        let invented = await pair.say("no-such-suggestion", as: quiet)

        #expect(linked.isError)
        #expect(linked.text == invented.text)
        #expect(linked.text.contains(BridgeProfileTrouble.launchedUnasked.sentence))
    }

    @Test("suggestion is passed alone", arguments: ["workspace", "project", "profile"])
    func alone(argument: String) async throws {
        let pair = try await pair("link-alone")

        let answer = await pair.say(as: pair.crossing.world.homeAgent, extra: [argument: .string("Akira")])

        #expect(answer.text == WorkspaceSayTrouble.suggestionAlone.sentence)
    }

    @Test("the owner approves every message along a suggestion, and never for good")
    func approval() {
        let tool = BridgeToolApproval.toolPrefix + WorkspaceSayTool.name
        let along: JSONValue = .object(["suggestion": .string("s"), "message": .string("m")])
        let plain: JSONValue = .object(["workspace": .string("w"), "message": .string("m")])

        #expect(!BridgeToolApproval.isSelfApproved(toolName: tool, input: along, inWorkspace: true))
        #expect(BridgeToolApproval.crossesProfile(toolName: tool, input: along))
        #expect(BridgeToolApproval.isSelfApproved(toolName: tool, input: plain, inWorkspace: true))
    }

    @Test("the approval card names the real workspace and profile to the owner")
    func approvalLine() async throws {
        let pair = try await pair("link-line")
        let input: JSONValue = .object(["suggestion": .string(pair.card.id.rawValue)])
        let tool = BridgeToolApproval.toolPrefix + WorkspaceSayTool.name

        let line = await WorkSuggestionLink.approvalLine(
            for: tool, input: input, from: pair.crossing.chat, store: pair.crossing.store
        )

        #expect(line == "To Faraway Workspace in faraway-project, in the profile Akira")
    }

    @Test("the notice of the first turn's end names no profile")
    func notice() async throws {
        let pair = try await pair("link-notice")
        let far = pair.crossing.world.farWorkspace
        let session = try #require(pair.far.sessionID)
        try await pair.crossing.store.watchFirstTurn(
            of: StartedWorkspaceSummary(workspaceID: far.id, name: "Lay it out", branch: far.branch, path: far.path),
            for: pair.crossing.chat
        )

        let told = try await pair.crossing.store.settleWorkspaceDoneWatches(
            on: far.id, ending: .finished(lastMessage: "Done."), in: session, isSubagentChat: false
        )
        let notice = try #require(
            try await pair.crossing.store.pendingDeliveries(sessionID: pair.crossing.chat).compactMap(\.crewMessage).last
        )

        #expect(told.map(\.id) == [pair.crossing.chat])
        #expect(notice.sent.contains(pair.card.id.rawValue))
        #expect(!notice.sent.contains("Akira"))
    }

    @Test("a first turn that ends before the link is written names no profile either")
    func noticeBeforeTheLink() async throws {
        let pair = try await pair("link-early", linked: false)
        let far = pair.crossing.world.farWorkspace
        try await pair.crossing.store.watchFirstTurn(
            of: StartedWorkspaceSummary(workspaceID: far.id, name: "Lay it out", branch: far.branch, path: far.path),
            for: pair.crossing.chat
        )

        _ = try await pair.crossing.store.settleWorkspaceDoneWatches(
            on: far.id, ending: .finished(lastMessage: "Done."), in: pair.far.sessionID, isSubagentChat: false
        )
        let notice = try #require(
            try await pair.crossing.store.pendingDeliveries(sessionID: pair.crossing.chat).compactMap(\.crewMessage).last
        )

        #expect(!notice.sent.contains("Akira"))
        #expect(notice.sent.contains("a workspace started from this chat"))
        #expect(!notice.sent.contains("use workspace_say"))
    }

    @Test("a subagent, an archived chat and an archived workspace open no way across")
    func closedEnds() async throws {
        let crew = try await pair("link-crew")
        let member = try await crew.crossing.store.upsert(Session(
            workspaceID: crew.crossing.world.farWorkspace.id, parentSessionID: crew.far.sessionID, title: "Helper"
        ))
        let subagent = BridgeIdentity(
            sessionID: member.id, workspaceID: crew.crossing.world.farWorkspace.id, role: .workspace, launchedAsking: true
        )
        let gone = try await pair("link-gone")
        try await gone.crossing.store.update(sessionID: gone.crossing.chat) { $0.archivedAt = Date() }
        let archived = try await pair("link-archived")
        try await archived.crossing.store.update(workspaceID: archived.crossing.world.farWorkspace.id) { $0.state = .archived }

        let refused = WorkspaceSayTrouble.suggestionUnreachable.sentence
        #expect(await crew.say(as: subagent).text == refused)
        #expect(await gone.say(as: gone.far).text == refused)
        #expect(await archived.say(as: archived.crossing.world.homeAgent).text == refused)
    }

    @Test("the same words twice along a suggestion are stopped, without naming the other side")
    func throttled() async throws {
        let pair = try await pair("link-throttle")

        _ = await pair.say(as: pair.crossing.world.homeAgent)
        let again = await pair.say(as: pair.crossing.world.homeAgent)

        #expect(again.isError)
        #expect(!again.text.contains(ProfileScopeWorld.farWorkspaceName))
    }

    @Test("withdrawing a card that started in another profile does not say where or as what")
    func withdrawn() async throws {
        let pair = try await pair("link-withdraw")

        let answer = await WorkWithdrawTool().call(
            pair.crossing.world.request("work_withdraw", ["suggestion_id": .string(pair.card.id.rawValue)]),
            as: pair.crossing.world.homeAgent, store: pair.crossing.store
        )

        #expect(answer.text == WorkSuggestTrouble.startedOutOfReach.sentence)
    }

    @Test("work_suggest answers alike for a project elsewhere and a folder nobody has, open or closed", arguments: [true, false])
    func suggestReveals(isOpen: Bool) async throws {
        let crossing = try await SuggestionCrossingWorld.make("link-suggest")
        if isOpen { try await crossing.open(.initial, crossing.world.akira) }
        func ask(_ path: String) async throws -> String {
            let answer = await WorkSuggestTool().call(
                crossing.world.request("work_suggest", [
                    "title": .string("T"), "why": .string("W"), "prompt": .string("P"), "project": .string(path),
                ]),
                as: crossing.world.homeAgent, store: crossing.store
            )
            let id = try #require(try await crossing.store.workSuggestions(sessionID: crossing.chat).last?.id.rawValue)
            return answer.text.replacingOccurrences(of: id, with: "<id>")
                .replacingOccurrences(of: path.replacingOccurrences(of: "/", with: "\\/"), with: "<path>")
                .replacingOccurrences(of: path, with: "<path>")
        }

        #expect(try await ask(crossing.world.farProject.path) == (try await ask("/tmp/nobody-has-this")))
    }
}
