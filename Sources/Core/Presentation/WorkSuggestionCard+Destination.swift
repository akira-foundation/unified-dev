import Foundation

extension WorkSuggestionCard {
    public static let profilePickerTitle = "Add to profile"

    public struct Notice: Sendable, Hashable, Identifiable {
        public let text: String
        public let opens: Profile?

        public var id: String { text }

        public var openTitle: String? { opens.map { "Make \($0.name) Reachable" } }
    }

    static func destination(for suggestion: WorkSuggestion, in context: Context) -> WorkSuggestionDestination? {
        suggestion.state == .pending ? context.destination : nil
    }

    public static func profileChoices(for suggestion: WorkSuggestion, in context: Context) -> [Profile] {
        destination(for: suggestion, in: context)?.choices ?? []
    }

    public static func notices(for suggestion: WorkSuggestion, in context: Context) -> [Notice] {
        guard let destination = destination(for: suggestion, in: context), let reach = destination.reach else { return [] }
        let accounts = WorkSuggestionWording.usesAccounts(of: destination.profile.name)
        var notices: [Notice] = []
        if !reach.destinationIsOpen {
            notices.append(Notice(
                text: WorkSuggestionWording.destinationClosed(reach.destination.name), opens: reach.destination
            ))
        }
        if let origin = reach.origin, !reach.originIsOpen {
            notices.append(Notice(text: WorkSuggestionWording.originClosed(origin.name), opens: origin))
        }
        if reach.origin != nil, !reach.closed.isEmpty {
            notices.append(Notice(text: WorkSuggestionWording.startsUnlinked, opens: nil))
        }
        let saysAccounts = destination.project == nil
        if reach.linksBothSides, let obstacle = reach.obstacle {
            let blocked = WorkSuggestionWording.cannotWrite(obstacle, chatLeadsProject: reach.chatLeadsProject)
            notices.append(Notice(text: blocked, opens: nil))
        }
        if reach.linksBothSides, reach.obstacle == nil {
            let words = (saysAccounts ? [accounts] : []) + [WorkSuggestionWording.bothSidesWrite]
            return [Notice(text: words.joined(separator: " "), opens: nil)]
        }
        return (saysAccounts ? [Notice(text: accounts, opens: nil)] : []) + notices
    }

    static func offers(for suggestion: WorkSuggestion, toward destination: WorkSuggestionDestination, in context: Context) -> [Offer]? {
        let hasClosedProfile = !(destination.reach?.closed.isEmpty ?? true)
        guard let project = destination.project else {
            guard hasClosedProfile else { return nil }
            return [Offer(
                action: .startWithoutMessages, title: "Add and Start Without Messages",
                accessibilityLabel: "Add \(context.projectName) as a project in \(destination.profile.name) and start a new "
                    + "workspace in it that cannot exchange messages with this chat",
                isProminent: false
            )]
        }
        guard !hasClosedProfile else {
            return [Offer(
                action: .startWithoutMessages, title: "Start Without Messages",
                accessibilityLabel: "Start a new workspace in \(project.name) in \(destination.profile.name) that cannot "
                    + "exchange messages with this chat",
                isProminent: false
            )]
        }
        let title = destination.reach == nil ? "New Workspace" : "Start in \(destination.profile.name)"
        return [Offer(
            action: .newWorkspace, title: title,
            accessibilityLabel: "Start as a new workspace in \(project.name) in \(destination.profile.name)", isProminent: true
        )]
    }

    static func targetLine(toward destination: WorkSuggestionDestination) -> String? {
        guard let project = destination.project else { return nil }
        guard destination.reach == nil else {
            return WorkSuggestionWording.alreadyProject(project.name, in: destination.profile.name)
        }
        return project.hidden
            ? "In \(project.name), which is hidden from the sidebar. Starting it brings the project back."
            : "In \(project.name)"
    }
}
