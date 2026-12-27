import Foundation

public struct OpenPullRequestMark: Sendable, Hashable {
    public static let symbol = "arrow.triangle.pull"

    public let numbers: [Int]
    public let isWaitingToArchive: Bool

    public init?(open: [Int], isWaitingToArchive: Bool, current: PullRequest?) {
        guard !open.isEmpty else { return nil }
        if let current, current.isOpen, open == [current.number], !isWaitingToArchive { return nil }
        numbers = open
        self.isWaitingToArchive = isWaitingToArchive
    }

    public var count: String { "\(numbers.count)" }

    public var label: String { OpenPullRequestStanding.stillOpen(numbers) }

    public var help: String {
        guard isWaitingToArchive else {
            return "\(label). This workspace can be archived once \(OpenPullRequestStanding.settled(numbers))."
        }
        return "\(label). This workspace will be archived once \(OpenPullRequestStanding.settled(numbers))."
    }
}
