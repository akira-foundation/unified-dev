import Foundation
import Synchronization

final class SocketWriter: Sendable {
    enum Outcome: Sendable {
        case sent
        case refused
        case failed
        case tookTooLong
    }

    private let descriptor: Int32
    private let limit: Duration?
    private let isUsable = Mutex(true)

    init(descriptor: Int32, limit: Duration?) {
        self.descriptor = descriptor
        self.limit = limit
    }

    func send(_ payload: [UInt8]) -> Outcome {
        isUsable.withLock { isUsable in
            guard isUsable else { return .refused }
            let outcome = transmit(payload)
            isUsable = outcome == .sent
            return outcome
        }
    }

    func closeDescriptor() {
        isUsable.withLock { isUsable in
            isUsable = false
            Darwin.close(descriptor)
        }
    }

    private func transmit(_ payload: [UInt8]) -> Outcome {
        let deadline = limit.map { SuspendingClock.now + $0 }
        var offset = 0
        while offset < payload.count {
            let sent = payload.withUnsafeBufferPointer { bytes in
                Darwin.write(descriptor, bytes.baseAddress! + offset, bytes.count - offset)
            }
            if sent >= 0 {
                offset += sent
                continue
            }
            switch errno {
            case EINTR: continue
            case EAGAIN:
                guard waitForRoom(until: deadline) else { return .tookTooLong }
            default: return .failed
            }
        }
        return .sent
    }

    private func waitForRoom(until deadline: SuspendingClock.Instant?) -> Bool {
        var entry = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
        guard let deadline else {
            poll(&entry, 1, -1)
            return true
        }
        let left = SuspendingClock.now.duration(to: deadline)
        guard left > .zero else { return false }
        let milliseconds = Int32(clamping: Int64((left / .milliseconds(1)).rounded(.up)))
        return poll(&entry, 1, milliseconds) != 0
    }
}
