import Foundation
import Synchronization

final class WatchedChild: Sendable {
    let pid: pid_t
    private let reaped = Mutex(false)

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
            var exited = launched
            var info = siginfo_t()
            while waitid(P_PID, id_t(exited.pid), &info, WEXITED | WNOWAIT) != 0, errno == EINTR {}
            child.reaped.withLock { reaped in
                exited.waitUntilExit()
                reaped = true
            }
            onExit(exited.terminationStatus ?? -1)
        }
        reaper.stackSize = 256 * 1_024
        reaper.start()
        return child
    }

    var isRunning: Bool { !reaped.withLock { $0 } }

    func signalGroup(_ signal: Int32) {
        reaped.withLock { reaped in
            guard !reaped else { return }
            _ = killpg(pid, signal)
        }
    }

    func stop(grace: Duration) {
        signalGroup(SIGTERM)
        Task.detached { [self] in
            try? await Task.sleep(for: grace)
            signalGroup(SIGKILL)
        }
    }
}
