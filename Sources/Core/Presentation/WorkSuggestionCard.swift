import Foundation

public enum WorkSuggestionCard {
    public static let heading = "Suggested work"

    public enum Action: String, Sendable, Hashable {
        case newWorkspace
        case here
        case addProjectAndStart
        case addAnyway
        case addWithoutScripts
        case startWithoutMessages
        case startOrchestrator
        case openAsDraft
        case dismiss

        public var press: Press {
            switch self {
            case .newWorkspace, .addProjectAndStart, .startOrchestrator, .startWithoutMessages: .start(.newWorkspace)
            case .addAnyway: .startAsShown
            case .addWithoutScripts: .startWithoutScripts
            case .here: .start(.here)
            case .openAsDraft: .openDraft
            case .dismiss: .dismiss
            }
        }
    }

    public enum Press: Sendable, Hashable {
        case start(WorkSuggestionLaunch.Choice)
        case startAsShown
        case startWithoutScripts
        case openDraft
        case dismiss
    }

    public static let openAsDraftTitle = "Open as Draft"

    public struct Offer: Sendable, Hashable {
        public let action: Action
        public let title: String
        public let accessibilityLabel: String
        public let isProminent: Bool
    }

    public struct Context: Sendable, Hashable {
        public var projectName: String
        public var workspaceName: String?
        public var projectIsHidden: Bool
        public var chatIsSubagent: Bool
        public var workspaceWasStartedByAnAgent: Bool
        public var projectIsInUnifiedDev: Bool
        public var question: RepositorySetupQuestion?
        public var destination: WorkSuggestionDestination?
        public var startedInProfile: String?

        public init(
            projectName: String,
            workspaceName: String?,
            projectIsHidden: Bool = false,
            chatIsSubagent: Bool = false,
            workspaceWasStartedByAnAgent: Bool = false,
            projectIsInUnifiedDev: Bool = true,
            question: RepositorySetupQuestion? = nil,
            destination: WorkSuggestionDestination? = nil,
            startedInProfile: String? = nil
        ) {
            self.projectName = projectName
            self.workspaceName = workspaceName
            self.projectIsHidden = projectIsHidden
            self.chatIsSubagent = chatIsSubagent
            self.workspaceWasStartedByAnAgent = workspaceWasStartedByAnAgent
            self.projectIsInUnifiedDev = projectIsInUnifiedDev
            self.question = question
            self.destination = destination
            self.startedInProfile = startedInProfile
        }
    }

    public enum OpenTarget: Sendable, Hashable {
        case workspace(WorkspaceID)
        case session(SessionID)
    }

    public static func offers(for suggestion: WorkSuggestion, in context: Context) -> [Offer] {
        guard suggestion.state == .pending else { return [] }
        let dismiss = Offer(
            action: .dismiss, title: "Dismiss",
            accessibilityLabel: "Dismiss the suggestion \(suggestion.title)", isProminent: false
        )
        if question(for: suggestion, in: context) == nil, let destination = context.destination,
           destination.project != nil || destination.reach != nil,
           suggestion.target.isFolder || destination.reach?.origin != nil,
           let offers = offers(for: suggestion, toward: destination, in: context) {
            return offers + [dismiss]
        }
        switch suggestion.target {
        case .sameProject, .project:
            var offers = [Offer(
                action: .newWorkspace, title: "New Workspace",
                accessibilityLabel: "Start as a new workspace in \(context.projectName)", isProminent: true
            )]
            if suggestion.target == .sameProject, let workspace = context.workspaceName, !context.chatIsSubagent {
                offers.append(Offer(
                    action: .here, title: "Here",
                    accessibilityLabel: "Start here, as a subagent in \(workspace)",
                    isProminent: false
                ))
            }
            if context.workspaceWasStartedByAnAgent, opensAsDraft(suggestion, in: context) {
                offers.append(Offer(
                    action: .openAsDraft, title: openAsDraftTitle,
                    accessibilityLabel: "Open in the New Workspace composer for \(context.projectName), as a workspace of your own",
                    isProminent: false
                ))
            }
            return offers + [dismiss]
        case .folder where question(for: suggestion, in: context) != nil:
            var offers = [Offer(
                action: .addAnyway, title: "Add Anyway",
                accessibilityLabel: "Add \(context.projectName) as a project with everything listed, and start a new workspace in it",
                isProminent: false
            )]
            if context.question?.hasScripts == true {
                offers.append(Offer(
                    action: .addWithoutScripts, title: "Add Without Scripts",
                    accessibilityLabel: "Add \(context.projectName) as a project and start a new workspace in it, "
                        + "without running its setup and archive scripts",
                    isProminent: false
                ))
            }
            return offers + [dismiss]
        case .folder:
            return [
                Offer(
                    action: .addProjectAndStart, title: "Add Project and Start",
                    accessibilityLabel: "Add \(context.projectName) as a project and start a new workspace in it",
                    isProminent: true
                ),
                dismiss,
            ]
        case .remote:
            return [dismiss]
        case .orchestrator:
            return [
                Offer(
                    action: .startOrchestrator, title: "Start Orchestrator",
                    accessibilityLabel: "Start an orchestrator in \(context.projectName) and deliver the message to it",
                    isProminent: true
                ),
                dismiss,
            ]
        }
    }

    public static func opensAsDraft(_ suggestion: WorkSuggestion) -> Bool {
        guard suggestion.state == .pending else { return false }
        switch suggestion.target {
        case .sameProject, .project: return true
        case .folder, .remote, .orchestrator: return false
        }
    }

    public static func opensAsDraft(_ suggestion: WorkSuggestion, in context: Context) -> Bool {
        opensAsDraft(suggestion) && context.projectIsInUnifiedDev && context.destination?.reach?.origin == nil
    }

    public static func targetLine(for suggestion: WorkSuggestion, in context: Context) -> String? {
        if let destination = destination(for: suggestion, in: context), let line = targetLine(toward: destination) {
            return line
        }
        return switch suggestion.target {
        case .sameProject:
            context.projectIsHidden
                ? "In \(context.projectName), which is hidden from the sidebar. A new workspace brings the project back."
                : nil
        case .project:
            context.projectIsHidden
                ? "In \(context.projectName), which is hidden from the sidebar. Starting it brings the project back."
                : "In \(context.projectName)"
        case .folder(let path):
            "In \(path), which is not in Unified Dev yet. Starting it adds the folder as a project first."
        case .remote(let slug):
            WorkSuggestionWording.cloneFirst(slug)
        case .orchestrator:
            WorkSuggestionWording.awaitsOrchestrator(context.projectName)
        }
    }

    public static func question(for suggestion: WorkSuggestion, in context: Context) -> RepositorySetupQuestion? {
        guard suggestion.state == .pending, case .folder = suggestion.target else { return nil }
        return context.question
    }

    public static func statusLine(for suggestion: WorkSuggestion, in context: Context) -> String? {
        guard question(for: suggestion, in: context) == nil, let line = statusLine(for: suggestion) else { return nil }
        guard case .startedWorkspace = suggestion.state, let profile = context.startedInProfile else { return line }
        return "\(line) in \(profile)"
    }

    public static func statusLine(for suggestion: WorkSuggestion) -> String? {
        switch suggestion.state {
        case .pending: suggestion.failure
        case .starting: "Starting"
        case .startedWorkspace(_, let name), .startedHere(_, let name): "Started as \(name)"
        case .dismissed: "Dismissed"
        case .withdrawn: WorkSuggestionWording.withdrawn
        }
    }

    public static func openTarget(for suggestion: WorkSuggestion) -> OpenTarget? {
        switch suggestion.state {
        case .startedWorkspace(let workspaceID, _):
            .workspace(workspaceID)
        case .startedHere(let sessionID, _):
            sessionID.rawValue.isEmpty ? nil : .session(sessionID)
        case .pending, .starting, .dismissed, .withdrawn:
            nil
        }
    }

    public static func accessibilityLabel(for suggestion: WorkSuggestion) -> String {
        "\(heading(for: suggestion)): \(suggestion.title)"
    }

    public static func heading(for suggestion: WorkSuggestion) -> String {
        guard case .orchestrator = suggestion.target else { return heading }
        return "Message waiting for an orchestrator"
    }

    public static func promptLabel(for suggestion: WorkSuggestion) -> String {
        guard case .orchestrator = suggestion.target else { return "Prompt" }
        return "Message"
    }
}
