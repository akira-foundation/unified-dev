import Foundation

extension WorkSuggestionWording {
    public static let setupAsksFirst = """
        This repository has settings or hooks of its own that can run commands on this Mac, or that \
        Unified Dev does not know. Nothing was added. Add Project and Start shows them and asks you first.
        """

    public static func question(_ question: RepositorySetupQuestion) -> String {
        question.hasChanged
            ? "This repository's settings or hooks changed after you were asked, so nothing was added. It now has:"
            : "This repository has settings or hooks that can run commands on this Mac, or that Unified Dev does not know:"
    }

    public static let questionAdvice = """
        An agent chose this folder and can set these up. Add Anyway adds this repository exactly as \
        listed here, and everything listed can then run whenever git works in it.
        """

    static func unreadableSetup(
        _ root: String, _ reasons: [String], beside findings: [RepositorySetupFinding]
    ) -> String {
        let names = findings.map(\.name).joined(separator: ", ")
        let found = findings.isEmpty ? "" : ", and what it could read holds \(names)"
        return byHand(
            root,
            because: "Unified Dev could not read its git configuration or hooks (\(reasons.joined(separator: "; ")))\(found)"
        )
    }

    static func maskedSetup(_ root: String, _ finding: RepositorySetupFinding) -> String {
        byHand(root, because: "\(finding.name) holds what looks like a credential in a setting git may run, so it cannot be shown to you whole")
    }

    static func setupTooLong(_ root: String) -> String {
        byHand(root, because: "its own settings and hooks are too long to show you whole on this card")
    }

    private static func byHand(_ root: String, because reason: String) -> String {
        """
        Unified Dev does not add \(root) as a project from a suggestion, because \(reason). An agent \
        can set that up, so the choice is yours: if you trust this repository, add it yourself with \
        Add Project and start the work from there.
        """
    }
}
