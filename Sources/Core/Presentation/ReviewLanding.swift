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

    public enum Follow: Equatable, Sendable {
        case ignore
        case align
        case jump
    }

    private enum Watch: Equatable, Sendable {
        case none
        case checking
        case resting
        case away
    }

    public private(set) var isSettled = false
    public private(set) var retries = 0
    private var watch = Watch.none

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
        watch = .none
    }

    public mutating func reopen() {
        isSettled = false
        if watch != .away { watch = .none }
    }

    public mutating func startWatch() {
        watch = .checking
    }

    public mutating func stopWatch() {
        watch = .none
    }

    public mutating func rest() {
        watch = .resting
    }

    public mutating func leave() {
        watch = .away
    }

    public func needsWatch(after sight: Sight) -> Bool {
        guard !isSettled else { return false }
        return watch == .none || (watch == .resting && (sight == .missed || sight == .landed))
    }

    public func follow(_ sight: Sight, isMeasured: Bool) -> Follow {
        guard !isSettled, watch != .away else { return .ignore }
        if watch == .none { return .jump }
        guard sight == .missed else { return .ignore }
        return isMeasured ? .align : .jump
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
