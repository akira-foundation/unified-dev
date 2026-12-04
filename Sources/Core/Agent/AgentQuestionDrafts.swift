import Foundation

public struct AgentQuestionDrafts: Sendable, Equatable {
    private var drafts: [String: AgentQuestionDraft] = [:]
    private var ledger: AgentQuestionDraftLedger

    public init(limit: Int) {
        ledger = AgentQuestionDraftLedger(limit: limit)
    }

    public var count: Int { drafts.count }

    public func draft(for key: String) -> AgentQuestionDraft {
        drafts[key] ?? AgentQuestionDraft()
    }

    public mutating func change(_ key: String, _ edit: (inout AgentQuestionDraft) -> Void) {
        var draft = draft(for: key)
        edit(&draft)
        drafts[key] = draft
        ledger.used(key)

        for spare in ledger.dropping(where: { drafts[$0]?.isUntouched ?? true }) {
            drafts.removeValue(forKey: spare)
        }
    }
}

extension AgentQuestionDraft {
    var isUntouched: Bool {
        isEmpty && walked == nil && isWritingOther.isEmpty
    }
}
