import Foundation
import Synchronization

public final class TerminalShell: Sendable {
    public let pid: pid_t
    private let isCollected = Mutex(false)

    public init(pid: pid_t) {
        self.pid = pid
    }

    deinit {
        collect()
    }

    public func hangUp() {
        killpg(pid, SIGHUP)
        killpg(pid, SIGTERM)
    }

    public func finish() {
        killpg(pid, SIGKILL)
        collect()
    }

    @discardableResult
    public func collect() -> Bool {
        let isFirst = isCollected.withLock { collected in
            defer { collected = true }
            return !collected
        }
        guard isFirst else { return false }

        let collector = Thread { [pid] in
            var child = SpawnedChild(pid: pid)
            child.waitUntilExit()
        }
        collector.stackSize = 256 * 1_024
        collector.start()
        return true
    }
}
