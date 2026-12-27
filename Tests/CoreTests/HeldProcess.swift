import Foundation
import Synchronization
import Testing
@testable import Core

final class HeldProcess: AgentProcessing {
    let lines: AsyncThrowingStream<String, Error>
    private let process: any AgentProcessing
    private let mayExit: @Sendable () -> Bool
    private let kills = Mutex(0)

    init(
        _ process: any AgentProcessing,
        answersOnce mayAnswer: @escaping @Sendable () -> Bool,
        exitsOnce mayExit: @escaping @Sendable () -> Bool
    ) {
        self.process = process
        self.mayExit = mayExit
        let (held, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        lines = held
        let forwarding = Task {
            do {
                for try await line in process.lines {
                    if ClaudeAliasProbe.initModel(in: line) != nil {
                        await waitUntil("the CLI has sent its requests", within: .seconds(20)) { mayAnswer() || !process.isRunning }
                    }
                    continuation.yield(line)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in forwarding.cancel() }
    }

    var errorLines: AsyncStream<String> { process.errorLines }
    var isRunning: Bool { process.isRunning }
    var wasKilledByTheProbe: Bool { kills.withLock { $0 > 0 } }
    var exitStatus: Int32 {
        get async {
            let status = await process.exitStatus
            await waitUntil("every request has been passed on", mayExit)
            return status
        }
    }

    func writeLine(_ text: String) { process.writeLine(text) }
    func closeStdin() { process.closeStdin() }
    func terminate() { process.terminate() }
    func kill() {
        kills.withLock { $0 += 1 }
        process.kill()
    }
}
