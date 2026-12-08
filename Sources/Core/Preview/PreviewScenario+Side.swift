import Foundation

extension PreviewScenario {
    public struct Side: Sendable, Equatable, Codable {
        public var quote: String
        public var messages: [Line]

        public init(quote: String, messages: [Line]) {
            self.quote = quote
            self.messages = messages
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            quote = try container.decode(String.self, forKey: .quote)
            messages = try container.decodeIfPresent([Line].self, forKey: .messages) ?? []
        }

        public func texts() -> [(speaker: Line.Speaker, text: String)] {
            messages.enumerated().map { place, line in
                guard place == 0, let reply = ReplyQuote(selection: trimmedQuote) else { return (line.from, line.text) }
                return (line.from, ReplyQuote.message(line.text, quoting: [reply]))
            }
        }

        var trimmedQuote: String { quote.trimmingCharacters(in: .whitespacesAndNewlines) }

        func problems(in chat: Chat) -> [String] {
            var found = quoteProblems(in: chat)
            if messages.first?.from != .user {
                found.append("the side conversation of \"\(chat.title)\" has to open with the owner's question")
            }
            if messages.contains(where: { $0.from == .app || $0.question != nil || $0.handoff != nil }) {
                found.append("a line in the side conversation of \"\(chat.title)\" is not a question or an answer")
            }
            if messages.contains(where: { $0.text.isEmpty }) {
                found.append("a line in the side conversation of \"\(chat.title)\" says nothing")
            }
            return found
        }

        private func quoteProblems(in chat: Chat) -> [String] {
            let quoted = trimmedQuote
            guard !quoted.isEmpty else { return ["the side conversation of \"\(chat.title)\" quotes nothing"] }
            guard chat.messages.contains(where: { $0.from == .agent && $0.text.contains(quoted) }) else {
                return ["the side conversation of \"\(chat.title)\" quotes a passage no agent reply in it says"]
            }
            return []
        }
    }

    public static func shownSideConversationKey(_ id: SessionID) -> String {
        "preview.session.\(id.rawValue).sideConversationShown"
    }

    internal static func sideProblems(in workspace: Workspace) -> [String] {
        var found: [String] = []
        for chat in workspace.chats {
            guard let side = chat.side else { continue }
            found += side.problems(in: chat)
            if workspace.state.isArchived {
                found.append("\"\(chat.title)\" opens a side conversation in an archived workspace, which cannot hold one")
            }
        }
        return found
    }
}
