import Foundation

public enum SetupRunConfirmation {
    public struct Question: Equatable, Sendable {
        public var title: String
        public var message: String
        public var confirmLabel: String
        public var cancelLabel: String

        public init(title: String, message: String, confirmLabel: String, cancelLabel: String) {
            self.title = title
            self.message = message
            self.confirmLabel = confirmLabel
            self.cancelLabel = cancelLabel
        }
    }

    public static func cannotBeApproved(_ scripts: ProjectScriptQuestion) -> String {
        """
        This project was added from a suggestion, and Unified Dev cannot show you whole what its setup script \
        would run now, so it does not run it. Read these in the project:

        \(scripts.text)

        If you trust them, run the script in the workspace's terminal, or choose this \
        project's folder in Add Project, which ends these questions.
        """
    }

    public static func question(hasRunSetup: Bool, isAgentMidTurn: Bool, scripts: ProjectScriptQuestion? = nil) -> Question {
        var message = "Setup runs in the worktree, preparing its submodules and running any configured "
            + "setup script. It can take minutes, and Unified Dev cannot undo what it writes."

        if isAgentMidTurn {
            message += "\n\nAn agent is mid turn here. Setup does not stop it, so both "
                + "write to this worktree at once."
        }

        if let scripts {
            message += "\n\nThis project was added from a suggestion, and you have not approved what "
                + "would run now:\n\n\(scripts.text)"
        }

        return Question(
            title: hasRunSetup ? "Run setup again?" : "Run setup?",
            message: message,
            confirmLabel: hasRunSetup ? "Run Setup Again" : "Run Setup",
            cancelLabel: "Don\u{2019}t Run"
        )
    }
}
