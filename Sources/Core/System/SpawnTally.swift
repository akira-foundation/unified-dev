import Synchronization

public final class SpawnTally: Sendable, CustomStringConvertible {
    private struct Spawn {
        let command: String
        var outcome = "still running"
    }

    private let spawns = Mutex<[Spawn]>([])

    public init() {}

    public var count: Int {
        spawns.withLock { $0.count }
    }

    public var description: String {
        spawns.withLock { $0.map { "\($0.command) -> \($0.outcome)" } }.joined(separator: "\n")
    }

    func record(_ command: String, _ run: () async throws -> ShellBytes) async throws -> ShellBytes {
        let position = spawns.withLock {
            $0.append(Spawn(command: command))
            return $0.count - 1
        }
        let started = ContinuousClock.now
        do {
            let result = try await run()
            finish(position, "exit \(result.status)", since: started)
            return result
        } catch {
            finish(position, "\(error)", since: started)
            throw error
        }
    }

    private func finish(_ position: Int, _ outcome: String, since started: ContinuousClock.Instant) {
        let elapsed = started.duration(to: .now)
        spawns.withLock { $0[position].outcome = "\(outcome) after \(elapsed)" }
    }
}
