import Foundation

public enum OpenPullRequestStanding: Sendable, Equatable {
    case clear
    case open([Int])
    case lastSeenOpen([Int])
    case unchecked

    public static func resolve(_ read: OpenPullRequestsRead, open: [Int], lastSeenOpen: [Int]) -> OpenPullRequestStanding {
        switch read {
        case .open: open.isEmpty ? .clear : .open(open)
        case .noRemote: .clear
        case .noService: lastSeenOpen.isEmpty ? .clear : .lastSeenOpen(lastSeenOpen)
        case .unavailable: lastSeenOpen.isEmpty ? .unchecked : .lastSeenOpen(lastSeenOpen)
        }
    }

    public static let uncheckedSentence =
        "Unified Dev could not check whether a pull request opened from this workspace is still open."

    public var refusal: String? {
        switch self {
        case .clear, .unchecked:
            nil
        case .open(let numbers):
            "\(Self.stillOpen(numbers)). Merge or close \(Self.them(numbers)) before archiving."
        case .lastSeenOpen(let numbers):
            "\(Self.list(numbers)) \(numbers.count == 1 ? "was" : "were") open when Unified Dev last checked, "
                + "and it could not check again. Try again once it can reach the pull requests."
        }
    }

    public var unattendedRefusal: String? {
        self == .unchecked ? "\(Self.uncheckedSentence) Nothing was archived; try again shortly." : refusal
    }

    public func noticeAfterMerging(_ workspace: String) -> String? {
        switch self {
        case .clear:
            nil
        case .open(let numbers):
            "\(workspace) merged and stays in the sidebar. \(Self.stillOpen(numbers)). "
                + "It will be archived once \(Self.settled(numbers))."
        case .lastSeenOpen(let numbers):
            "\(workspace) merged and stays in the sidebar. \(Self.list(numbers)) "
                + "\(numbers.count == 1 ? "was" : "were") open when Unified Dev last checked, and it could not check again."
        case .unchecked:
            "\(workspace) merged and stays in the sidebar. \(Self.uncheckedSentence) It will check again."
        }
    }

    public static func stillOpen(_ numbers: [Int]) -> String {
        "\(list(numbers)) \(numbers.count == 1 ? "is" : "are") still open"
    }

    static func settled(_ numbers: [Int]) -> String {
        numbers.count == 1 ? "it is merged or closed" : "they are merged or closed"
    }

    private static func them(_ numbers: [Int]) -> String { numbers.count == 1 ? "it" : "them" }

    static func list(_ numbers: [Int]) -> String {
        let items = Set(numbers).sorted().map { "#\($0)" }
        guard items.count > 1, let last = items.last else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }
}
