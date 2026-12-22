import Foundation

public enum PullRequestProvenanceWording {
    public enum Tone: Sendable, Equatable {
        case positive
        case negative
        case caution
        case neutral
    }

    public static let openedByHand = "By hand or outside Unified Dev"
    public static let openedByHandFooter =
        "No chat in this workspace opened this pull request, so nothing is said about who did."
    public static let noTests = "No test command in this workspace's chats"
    public static let testsFooter =
        "Read from the shell commands the agents ran. A result is shown only when the command's own exit was seen."

    public static func outcome(_ outcome: PullRequestProvenance.Outcome) -> String {
        switch outcome {
        case .passed: "Passed"
        case .failed: "Failed"
        case .unclear(.noResult): "No result seen"
        case .unclear(.inBackground): "Ran in the background, result not seen"
        case .unclear(.cutShort): "Interrupted or timed out, result not seen"
        case .unclear(.refused): "Not run, the tool call was refused"
        case .unclear(.exitHidden): "Exit hidden by a pipe or a later command"
        case .unclear(.noTestsRan): "Exited cleanly, but said no tests ran"
        case .unclear(.failedPerhapsBeforeTheTests): "The command failed, perhaps before the tests"
        }
    }

    public static func tone(_ outcome: PullRequestProvenance.Outcome) -> Tone {
        switch outcome {
        case .passed: .positive
        case .failed: .negative
        case .unclear(.failedPerhapsBeforeTheTests): .caution
        case .unclear: .neutral
        }
    }

    public static func symbol(_ outcome: PullRequestProvenance.Outcome) -> String {
        switch outcome {
        case .passed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .unclear(.failedPerhapsBeforeTheTests): "exclamationmark.triangle.fill"
        case .unclear: "questionmark.circle"
        }
    }

    public static func freshness(_ freshness: PullRequestProvenance.Freshness) -> String {
        switch freshness {
        case .afterLastCommit: "after the last commit"
        case .beforeLastCommit: "stale, before the last commit"
        case .lastCommitUnknown: "last commit unknown"
        }
    }

    public static func isStale(_ freshness: PullRequestProvenance.Freshness) -> Bool {
        freshness == .beforeLastCommit
    }

    public static func runs(_ count: Int) -> String? {
        count > 1 ? "Ran \(count) times, the latest is shown" : nil
    }

    public static func agent(_ author: PullRequestProvenance.Author) -> String {
        author.agentKind.label
    }

    public static func model(_ author: PullRequestProvenance.Author) -> String {
        author.model.isEmpty ? "Not recorded" : author.model
    }
}
