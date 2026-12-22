import Foundation
import Testing
@testable import Core

@Suite("A preview scenario that opens a side conversation")
struct PreviewScenarioSideTests {
    private func refusal(_ json: String) -> String {
        do {
            _ = try PreviewScenario.read(Data(json.utf8))
            return ""
        } catch {
            return String(describing: error)
        }
    }

    private func chat(_ side: String) -> String {
        """
        {"projects":[{"name":"a","workspaces":[{"name":"w","branch":"w","chats":[
          {"title":"Plan","messages":[{"from":"user","text":"Why?"},
            {"from":"agent","text":"Because the cache is stale. It refreshes at six."}],
           "side":\(side)}]}]}]}
        """
    }

    @Test("a chat reads its side conversation with the quote and the lines after it")
    func reading() throws {
        let read = try PreviewScenario.read(Data(chat(#"""
            {"quote":"It refreshes at six.","messages":[
              {"from":"user","text":"Every day?"},{"from":"agent","text":"Yes."}]}
            """#).utf8))
        let side = try #require(read.projects[0].workspaces[0].chats[0].side)

        #expect(side.quote == "It refreshes at six.")
        #expect(side.messages.map(\.from) == [.user, .agent])
        #expect(side.messages.map(\.text) == ["Every day?", "Yes."])
    }

    @Test("a chat with no side conversation reads as one without")
    func absent() throws {
        let read = try PreviewScenario.read(Data(#"""
            {"projects":[{"name":"a","workspaces":[{"name":"w","branch":"w","chats":[
              {"title":"Plan","messages":[{"from":"user","text":"Go"}]}]}]}]}
            """#.utf8))

        #expect(read.projects[0].workspaces[0].chats[0].side == nil)
    }

    @Test("the first question carries the quote above it, as a reply to a quoted passage is sent")
    func quoteOnTheFirstQuestion() throws {
        let side = PreviewScenario.Side(quote: "It refreshes at six.", messages: [
            PreviewScenario.Line(from: .user, text: "Every day?"),
            PreviewScenario.Line(from: .agent, text: "Yes."),
        ])
        let reply = try #require(ReplyQuote(selection: "It refreshes at six."))
        let texts = side.texts()

        #expect(texts.map(\.text) == [ReplyQuote.message("Every day?", quoting: [reply]), "Yes."])
        #expect(texts[0].text.hasPrefix(reply.quoted))
    }

    @Test("a side conversation quoting nothing an agent said, or not opening with a question, is refused")
    func refusedShapes() {
        #expect(
            refusal(chat(#"{"quote":"Nobody said this.","messages":[{"from":"user","text":"Hm?"}]}"#))
                .contains("quotes a passage no agent reply in it says")
        )
        #expect(
            refusal(chat(#"{"quote":"  ","messages":[{"from":"user","text":"Hm?"}]}"#))
                .contains("quotes nothing")
        )
        #expect(
            refusal(chat(#"{"quote":"It refreshes at six.","messages":[{"from":"agent","text":"Hello."}]}"#))
                .contains("has to open with the owner's question")
        )
        #expect(
            refusal(chat(#"{"quote":"It refreshes at six.","messages":[{"from":"user","text":""}]}"#))
                .contains("says nothing")
        )
        for line in [
            #"{"from":"app","text":"x"}"#,
            #"{"from":"agent","question":{"parts":[{"question":"Which?"}]}}"#,
            #"{"from":"agent","handoff":{"agent":"codex","model":"gpt-5.6-sol"}}"#,
        ] {
            #expect(
                refusal(chat(#"{"quote":"It refreshes at six.","messages":[{"from":"user","text":"Q"},"# + line + "]}"))
                    .contains("is not a question or an answer")
            )
        }
    }

    @Test("a quote padded with blank space is matched and quoted without it")
    func paddedQuote() throws {
        let read = try PreviewScenario.read(Data(chat(
            #"{"quote":"\n  It refreshes at six.  \n","messages":[{"from":"user","text":"Every day?"}]}"#
        ).utf8))
        let side = try #require(read.projects[0].workspaces[0].chats[0].side)
        let reply = try #require(ReplyQuote(selection: "It refreshes at six."))

        #expect(side.texts()[0].text == ReplyQuote.message("Every day?", quoting: [reply]))
    }

    @Test("a side conversation in an archived workspace is refused")
    func archived() {
        #expect(
            refusal(#"""
                {"projects":[{"name":"a","workspaces":[{"name":"w","branch":"w","state":"archived","chats":[
                  {"title":"Plan","messages":[{"from":"agent","text":"Done."}],
                   "side":{"quote":"Done.","messages":[{"from":"user","text":"Sure?"}]}}]}]}]}
                """#).contains("cannot hold one")
        )
    }

    @Test("the scenario the side conversation shot uses quotes a sentence its agent said")
    func theScenarioOnDisk() throws {
        let root = URL(fileURLWithPath: #filePath)
            .resolvingSymlinksInPath()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .path
        let read = try PreviewScenario.read(path: root + "/Tools/scenarios/side-conversation.json")
        let chats = read.projects.flatMap(\.workspaces).flatMap(\.chats)
        let side = try #require(chats.compactMap(\.side).first)

        #expect(side.messages.map(\.from) == [.user, .agent])
    }
}

@Suite("Seeding a side conversation", .tags(.git, .subprocess), .scratchDirectory, .timeLimit(.minutes(1)))
struct PreviewScenarioSideSeedingTests {
    @Test("the side conversation is an open child of its chat, holding the quoted question and its answer")
    func seedsTheChild() async throws {
        let root = TestScratch.unique("preview-side")
        let manager = WorkspaceManager(
            store: try makeTestStore("preview-side"),
            workspacesRoot: URL(fileURLWithPath: root + "/workspaces", isDirectory: true)
        )
        let seeder = PreviewScenarioSeeder(manager: manager, scratchRoot: PreviewIdentity.scratch(in: root))
        let side = PreviewScenario.Side(quote: "It refreshes at six.", messages: [
            PreviewScenario.Line(from: .user, text: "Every day?"),
            PreviewScenario.Line(from: .agent, text: "Yes, including weekends."),
        ])
        _ = try await seeder.seed(PreviewScenario(projects: [
            PreviewScenario.Project(name: "tides", workspaces: [
                PreviewScenario.Workspace(name: "Cache", branch: "cache", chats: [
                    PreviewScenario.Chat(title: "Plan", messages: [
                        PreviewScenario.Line(from: .user, text: "Why?"),
                        PreviewScenario.Line(from: .agent, text: "The cache is stale. It refreshes at six."),
                    ], side: side),
                    PreviewScenario.Chat(title: "Notes", messages: [
                        PreviewScenario.Line(from: .agent, text: "Nothing to add."),
                    ]),
                ]),
            ]),
        ]))

        let store = manager.store
        let repo = try #require(try await store.repos().first)
        let workspace = try #require(try await store.workspaces(repoID: repo.id).first)
        let sessions = try await store.sessions(workspaceID: workspace.id)
        let parent = try #require(sessions.first { $0.title == "Plan" })
        let notes = try #require(sessions.first { $0.title == "Notes" })
        let child = try #require(sessions.first { $0.sideConversationParentID == parent.id })
        let rows = try await store.messages(sessionID: child.id, afterSeq: -1)
        let snapshot = try #require(try await store.sideConversationSnapshot(sessionID: child.id))
        let question = MessageCopyText.markdown(kind: rows[0].kind, payload: rows[0].payload)

        #expect(sessions.count == 3)
        #expect(!sessions.contains { $0.sideConversationParentID == notes.id })
        #expect(child.archivedAt == nil)
        #expect(TabSet.tabbable(sessions) == [parent.id, notes.id])
        #expect(rows.map(\.kind) == [.user, .assistantText])
        #expect(question == side.texts()[0].text)
        #expect(MessageCopyText.markdown(kind: rows[1].kind, payload: rows[1].payload) == "Yes, including weekends.")
        #expect(snapshot.parentID == parent.id)
        #expect(try await store.setting(SideConversation.contextDeliveredKey(child.id)) == "1")
        #expect(try await store.setting(PreviewScenario.shownSideConversationKey(child.id)) == "1")

        let unmarked = try await store.openSideConversation(parentID: notes.id)
        let all = try await store.sessions(workspaceID: workspace.id)
        let seeded = try await store.seededSideConversations(among: all)

        #expect(all.contains { $0.id == unmarked.id })
        #expect(seeded == [Store.SeededSideConversation(parent: parent, child: child)])
    }
}
