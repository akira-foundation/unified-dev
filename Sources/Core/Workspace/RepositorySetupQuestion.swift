import Foundation

public struct RepositorySetupApproval: Sendable, Hashable {
    let root: String
    let fingerprint: String?
    var items: Set<String> = []
    var skipsScripts = false

    public var withoutScripts: RepositorySetupApproval {
        var approval = self
        approval.skipsScripts = true
        return approval
    }

    func covers(_ setup: RepositoryOwnSetup) -> Bool {
        guard root == setup.root else { return false }
        guard let fingerprint else { return setup.items.isSubset(of: items) }
        return fingerprint == setup.fingerprint
    }
}

public struct RepositorySetupQuestion: Sendable, Hashable {
    public static let mostCharacters = 20_000

    enum Reason: Sendable, Hashable {
        case firstPress
        case folderChanged
        case newWorktree
    }

    public let findings: [RepositorySetupFinding]
    let reason: Reason
    public let approval: RepositorySetupApproval

    public var hasScripts: Bool { findings.contains(where: \.isProjectScript) }
}

extension RepositoryOwnSetup {
    var approval: RepositorySetupApproval {
        RepositorySetupApproval(root: root, fingerprint: fingerprint, items: items)
    }

    func refusal(approving approval: RepositorySetupApproval?) -> WorkSuggestionRefusal? {
        if let refusal = refusalToShow { return refusal }
        guard !findings.isEmpty, approval?.covers(self) != true else { return nil }
        return WorkSuggestionRefusal(
            WorkSuggestionWording.setupAsksFirst,
            question: RepositorySetupQuestion(findings: findings, reason: approval == nil ? .firstPress : .folderChanged, approval: self.approval)
        )
    }

    var refusalToShow: WorkSuggestionRefusal? { refusalToShow(for: root) }

    func refusalToShow(for root: String) -> WorkSuggestionRefusal? {
        guard unreadable.isEmpty else {
            return WorkSuggestionRefusal(WorkSuggestionWording.unreadableSetup(root, unreadable, beside: findings))
        }
        guard !isTooLong else { return WorkSuggestionRefusal(WorkSuggestionWording.setupTooLong(root)) }
        guard let masked = findings.first(where: { !$0.isShownWhole }) else { return nil }
        return WorkSuggestionRefusal(WorkSuggestionWording.maskedSetup(root, masked))
    }
}
