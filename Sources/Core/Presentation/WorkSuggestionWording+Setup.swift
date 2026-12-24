import Foundation

extension WorkSuggestionWording {
    public static let setupAsksFirst = """
        This folder has settings, hooks or scripts of its own that can run commands on this Mac, or that \
        Unified Dev does not know. Nothing was added. Add Project and Start shows them and asks you first.
        """

    static let folderSetupChanged = """
        What this project can run on this Mac differs from what the owner approved when it was added from \
        a suggestion, or it has not been started from that suggestion yet, so nothing was started. The \
        owner can press the button on the suggestion again, or start a workspace in the project themselves.
        """

    static let submodulesNotFetched = "its submodules could not be fetched, so what they hold cannot be shown"

    static let newWorktree = "in the new worktree"

    public static func question(_ question: RepositorySetupQuestion) -> String {
        switch question.reason {
        case .firstPress:
            "This folder has settings, hooks or scripts that can run commands on this Mac, or that Unified Dev does not know:"
        case .folderChanged:
            "What this folder can run changed, so nothing was added. It now has:"
        case .newWorktree:
            "The new worktree would hold more than was shown, so nothing was added. The folder and the worktree have:"
        }
    }

    public static let questionAdvice = """
        An agent chose this folder and can set these up. Add Anyway adds it exactly as listed here, and \
        everything listed can then run when git, Unified Dev or an agent works in it. What is listed can \
        start other programs, such as a package manager, and those can run more of what the folder holds.
        """

    public static let withoutScriptsAdvice = """
        Add Without Scripts also adds it, and leaves the setup script unrun until you press Run Setup. Before a \
        workspace is archived, Unified Dev asks whether to run the archive script.
        """

    static func unreadableSetup(
        _ root: String, _ reasons: [String], beside findings: [RepositorySetupFinding]
    ) -> String {
        let names = findings.map(\.name).joined(separator: ", ")
        let found = findings.isEmpty ? "" : ", and what it could read holds \(names)"
        return byHand(
            root,
            because: "Unified Dev could not read everything it can run (\(reasons.joined(separator: "; ")))\(found)"
        )
    }

    static func maskedSetup(_ root: String, _ finding: RepositorySetupFinding) -> String {
        byHand(root, because: "\(finding.name) holds what looks like a credential in something that may run, so it cannot be shown to you whole")
    }

    static func setupTooLong(_ root: String) -> String {
        byHand(root, because: "its own settings, hooks and scripts are too long to show you whole on this card")
    }

    private static func byHand(_ root: String, because reason: String) -> String {
        """
        Unified Dev does not add \(root) as a project from a suggestion, because \(reason). An agent \
        can set that up, so the choice is yours: if you trust this repository, add it yourself with \
        Add Project and start the work from there.
        """
    }
}
