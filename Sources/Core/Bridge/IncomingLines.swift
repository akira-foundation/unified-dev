import Foundation
import Synchronization

final class IncomingLines: Sendable {
    let lines: AsyncStream<String>

    private let continuation: AsyncStream<String>.Continuation
    private let limits: UnixSocketLimits
    private let buffer = LineBuffer()
    private let queue = Mutex(Queue())

    private struct Queue {
        var sizes: [Int] = []
        var bytes = 0
        var hasStarted = false
    }

    init(limits: UnixSocketLimits) {
        self.limits = limits
        (lines, continuation) = AsyncStream.makeStream(
            of: String.self,
            bufferingPolicy: .bufferingOldest(limits.queuedLines)
        )
    }

    var hasStarted: Bool { queue.withLock { $0.hasStarted } }

    func take(_ data: Data) -> UnixSocketBreach? {
        for line in buffer.take(data) {
            guard line.utf8.count <= limits.lineBytes else { return .lineTooLong }
            guard enqueue(line) else { return .queueTooLong }
        }
        return buffer.unfinishedBytes > limits.lineBytes ? .lineTooLong : nil
    }

    func finish() { continuation.finish() }

    private func enqueue(_ line: String) -> Bool {
        queue.withLock { queue in
            queue.hasStarted = true
            guard case .enqueued(let room) = continuation.yield(line) else { return false }
            queue.sizes.append(line.utf8.count)
            queue.bytes += line.utf8.count
            let read = queue.sizes.count - (limits.queuedLines - room)
            queue.bytes -= queue.sizes.prefix(read).reduce(0, +)
            queue.sizes.removeFirst(read)
            return queue.bytes <= limits.queuedBytes
        }
    }
}
