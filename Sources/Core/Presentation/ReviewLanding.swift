import Foundation

public struct ReviewLanding: Equatable, Sendable {
    public static let quickRetryLimit = 2
    public static let retryLimit = 4
    public static let quietPeriod = Duration.seconds(1)

    public enum Sight: Equatable, Sendable {
        case missed
        case undrawn
        case loading
        case landed
    }

    public enum Step: Equatable, Sendable {
        case settle
        case wait
        case jumpAgain
        case startOver
    }

    public private(set) var isSettled = false
    public private(set) var retries = 0

    public init() {}

    public static func detour(from destination: String, in paths: [String]) -> String? {
        paths.first { $0 != destination }
    }

    public var missedPeriod: Duration {
        retries < Self.quickRetryLimit ? .milliseconds(50) : Self.quietPeriod
    }

    public mutating func begin() {
        isSettled = false
        retries = 0
    }

    public mutating func reopen() {
        isSettled = false
    }

    public mutating func quietPeriodElapsed(_ sight: Sight) -> Step {
        guard sight != .loading else { return .wait }
        guard sight != .landed, retries < Self.retryLimit else {
            isSettled = true
            return .settle
        }
        retries += 1
        return retries <= Self.quickRetryLimit ? .jumpAgain : .startOver
    }
}
