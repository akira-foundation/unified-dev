import Foundation

public struct RepositorySetupApproval: Sendable, Hashable {
    let root: String
    let fingerprint: String
}

public struct RepositorySetupQuestion: Sendable, Hashable {
    public static let mostCharacters = 20_000

    public let findings: [RepositorySetupFinding]
    public let hasChanged: Bool
    public let approval: RepositorySetupApproval
}

extension RepositoryOwnSetup {
    var approval: RepositorySetupApproval {
        RepositorySetupApproval(root: root, fingerprint: fingerprint)
    }

    func refusal(approving approval: RepositorySetupApproval?) -> WorkSuggestionRefusal? {
        guard unreadable.isEmpty else {
            return WorkSuggestionRefusal(WorkSuggestionWording.unreadableSetup(root, unreadable, beside: findings))
        }
        guard !findings.isEmpty, approval != self.approval else { return nil }
        if let masked = findings.first(where: { !$0.isShownWhole }) {
            return WorkSuggestionRefusal(WorkSuggestionWording.maskedSetup(root, masked))
        }
        guard findings.reduce(0, { $0 + $1.line.count }) <= RepositorySetupQuestion.mostCharacters else {
            return WorkSuggestionRefusal(WorkSuggestionWording.setupTooLong(root))
        }
        return WorkSuggestionRefusal(
            WorkSuggestionWording.setupAsksFirst,
            question: RepositorySetupQuestion(findings: findings, hasChanged: approval != nil, approval: self.approval)
        )
    }
}
