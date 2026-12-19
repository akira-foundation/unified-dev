import Foundation
import Synchronization

final class WatchedChild: Sendable {
    let pid: pid_t
    private let exited = Mutex(false)

    private init(pid: pid_t) { self.pid = pid }

    static func start(
        executable: String, arguments: [String], environment: [String: String], cwd: String?,
        qualityOfService: QualityOfService, standardInput: Int32, standardOutput: Int32, standardError: Int32,
        onExit: @escaping @Sendable (Int32) -> Void = { _ in }
    ) throws -> WatchedChild {
        let launched = try SpawnedChild.launch(
            executable: executable, arguments: arguments, environment: environment, cwd: cwd,
            qualityOfService: qualityOfService, standardInput: standardInput,
            standardOutput: standardOutput, standardError: standardError
        )
        let child = WatchedChild(pid: launched.pid)
        let reaper = Thread {
            var reaped = launched
            var info = siginfo_t()
            while waitid(P_PID, id_t(reaped.pid), &info, WEXITED | WNOWAIT) != 0, errno == EINTR {}
            child.exited.withLock { $0 = true }
            reaped.waitUntilExit()
            onExit(reaped.terminationStatus ?? -1)
        }
        reaper.stackSize = 256 * 1_024
        reaper.start()
        return child
    }

    var isRunning: Bool { !exited.withLock { $0 } }

    func signalGroup(_ signal: Int32) {
        exited.withLock { exited in
            guard !exited else { return }
            _ = killpg(pid, signal)
        }
    }
}
