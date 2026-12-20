import Foundation
import Synchronization

public enum AgentLaunchPriority: Sendable, Hashable {
    case background
    case normal

    public static let settingKey = "agent.launch.background"
    public static let taskpolicy = "/usr/sbin/taskpolicy"
    public static let settingTitle = "Give my apps priority over agents"
    public static let settingFooter = "Agents and everything they run, such as builds and tests, use only what your other apps leave free. Your Mac stays responsive, but agents take much longer to finish."

    public static func stored(_ value: String?) -> AgentLaunchPriority {
        value == "1" ? .background : .normal
    }

    public static func storedValue(_ priority: AgentLaunchPriority) -> String {
        priority == .background ? "1" : "0"
    }

    public static func current(in store: Store?) async -> AgentLaunchPriority {
        guard let store else { return .normal }
        return stored(try? await store.setting(settingKey))
    }

    private static let chosenValue = Mutex(AgentLaunchPriority.normal)

    public static var chosen: AgentLaunchPriority {
        chosenValue.withLock { $0 }
    }

    public static func choose(_ priority: AgentLaunchPriority) {
        chosenValue.withLock { $0 = priority }
    }

    public var qualityOfService: QualityOfService {
        self == .background ? .background : .default
    }

    public var commandPrefix: [String] {
        self == .background ? [Self.taskpolicy, "-c", "background"] : []
    }
}
