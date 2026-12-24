import Foundation

extension WorkSuggestionWording {
    public static let profileGone = "That profile is no longer in Unified Dev. Choose another one."

    public static let closedMeanwhile = """
        A profile was closed to messages after this card was drawn, so nothing was started. Check the card \
        and press again.
        """

    public static let destinationChanged = """
        This folder now belongs to a different project or profile than the card showed, so nothing was \
        started. Check the card and press again.
        """

    public static let openingReach = """
        This opens the profile to every other profile, not only to this chat. You can turn it off in \
        Profile Settings.
        """

    public static func alreadyProject(_ project: String, in profile: String) -> String {
        "In \(project), which is already a project in \(profile). The new workspace starts there and uses the "
            + "accounts of \(profile)."
    }

    public static func usesAccounts(of profile: String) -> String {
        "The new workspace will use the accounts of \(profile)."
    }

    public static let bothSidesWrite = """
        It and this chat can write to each other, and you approve each message. This chat is also told once, \
        when the first turn there finishes, fails or stops to wait for you, with the agent's last message if it finished.
        """

    public static func destinationClosed(_ profile: String) -> String {
        "\(profile) does not accept messages from other profiles, so this chat cannot write to the new workspace."
    }

    public static func originClosed(_ profile: String) -> String {
        "\(profile) does not accept messages from other profiles, so replies from the new workspace will not "
            + "come back to this chat."
    }

    public static let startsUnlinked = """
        Started without messages, the two are not linked, and this chat is not told when the work finishes.
        """

    public static func cannotWrite(_ obstacle: WorkSuggestionReach.Obstacle, chatLeadsProject: Bool) -> String {
        let told = " This chat is still told once, when the first turn there finishes, fails or stops to wait for you, "
            + "with the agent's last message if it finished."
        switch (obstacle, chatLeadsProject) {
        case (.mode(let mode), false):
            return "This chat runs in \(mode.label), so neither side will be able to write to the other. Switch it "
                + "to \(PermissionMode.acceptEdits.label) before you start.\(told)"
        case (.mode(let mode), true):
            return "The new workspace will run in \(mode.label), as this chat does, so it will not be able to write "
                + "back. This chat can still write to it, and you approve each message.\(told)"
        case (.agent(.grok), true):
            return "The new workspace will run on \(AgentKind.grok.label), as this chat does, so it will not be able to "
                + "write back. This chat can still write to it, and you approve each message.\(told)"
        case (.agent(let agent), _):
            return "This chat runs on \(agent.label), which cannot write to other profiles, and the new workspace "
                + "will too.\(told)"
        }
    }
}
