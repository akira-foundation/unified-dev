import Observation
import SwiftUI
import Core

@MainActor
enum AgentQuestionCache {
    private static let values: NSCache<NSString, AgentQuestionsBox> = {
        let cache = NSCache<NSString, AgentQuestionsBox>()
        cache.countLimit = 64
        return cache
    }()

    static func questions(in ask: PermissionAsk) -> [AgentQuestion] {
        let key = askKey(ask) as NSString
        if let cached = values.object(forKey: key) { return cached.value }

        let value = AgentQuestionnaire.questions(in: ask.input)
        values.setObject(AgentQuestionsBox(value), forKey: key)
        return value
    }
}

final class AgentQuestionsBox {
    let value: [AgentQuestion]

    init(_ value: [AgentQuestion]) { self.value = value }
}

func askKey(_ ask: PermissionAsk) -> String {
    "\(ask.requestID)\u{1}\(ask.toolUseID)"
}

@MainActor
@Observable
final class AgentQuestionDraftStore {
    static let shared = AgentQuestionDraftStore()

    private(set) var drafts = AgentQuestionDrafts(limit: 64)

    func draft(for ask: PermissionAsk) -> AgentQuestionDraft {
        drafts.draft(for: askKey(ask))
    }

    func change(_ ask: PermissionAsk, _ edit: (inout AgentQuestionDraft) -> Void) {
        let key = askKey(ask)
        var draft = drafts.draft(for: key)
        edit(&draft)
        drafts.change(key) { $0 = draft }
    }
}
