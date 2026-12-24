import Foundation

public enum TerminalLaunchReading: Equatable, Sendable {
    case closed
    case unread
    case quiet
    case working
    case agent(hasReported: Bool, screen: [String])

    public static func read(
        isOpen: Bool, shell: Int32?, in table: ProcessTable?, hasReported: Bool, screen: [String]
    ) -> TerminalLaunchReading {
        guard isOpen else { return .closed }
        guard let shell, let table, let isBusy = table.isBusy(shell: shell) else { return .unread }
        guard table.interactiveAgentProcess(ofShell: shell) == nil else {
            return .agent(hasReported: hasReported, screen: screen)
        }
        return isBusy || table.hasChildInGroup(ofShell: shell) ? .working : .quiet
    }
}

public struct TerminalLaunchWatch: Equatable, Sendable {
    public static let quietBeforeGivingUp: Duration = .seconds(8)
    public static let stillBeforeStarted: Duration = .seconds(5)
    public static let longestStart: Duration = .seconds(120)

    private var beganAt: ContinuousClock.Instant?
    private var lastReadAt: ContinuousClock.Instant?
    private var quietSince: ContinuousClock.Instant?
    private var stillSince: ContinuousClock.Instant?
    private var agentScreen: [String]?

    public init() {}

    public mutating func isOver(after reading: TerminalLaunchReading, at readAt: ContinuousClock.Instant) -> Bool {
        guard reading != .closed else { return true }
        if let lastReadAt, readAt < lastReadAt { return false }
        lastReadAt = readAt
        let began = beganAt ?? readAt
        beganAt = began
        guard readAt - began < Self.longestStart else { return true }
        switch reading {
        case .closed:
            return true
        case .unread:
            return false
        case .working:
            quietSince = nil
            return agentScreen != nil
        case .quiet:
            let since = quietSince ?? readAt
            quietSince = since
            return agentScreen != nil || readAt - since >= Self.quietBeforeGivingUp
        case .agent(let hasReported, let screen):
            return hasReported || standsStill(screen, at: readAt)
        }
    }

    private mutating func standsStill(_ screen: [String], at readAt: ContinuousClock.Instant) -> Bool {
        let isBlank = screen.allSatisfy { $0.allSatisfy(\.isWhitespace) }
        let since = agentScreen == screen && !isBlank ? stillSince ?? readAt : readAt
        agentScreen = screen
        stillSince = since
        return readAt - since >= Self.stillBeforeStarted
    }
}
