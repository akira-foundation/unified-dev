import Foundation
import Synchronization

public final class UnixSocketConnection: Sendable {
    private static let readSize = 65_536

    private let descriptor: Int32
    private let queue = DispatchQueue(label: "io.akira.unifieddev.bridge.read")
    private let source: any DispatchSourceRead
    private let buffer = LineBuffer()
    private let state = Mutex(State.open)

    private enum State {
        case open
        case unwritable
        case closed
    }

    public let lines: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation

    init(descriptor: Int32) {
        self.descriptor = descriptor
        source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        (lines, continuation) = AsyncStream.makeStream(of: String.self, bufferingPolicy: .unbounded)

        let isProtected = ClosedOnExecSocket.failsWritesQuietly(descriptor)
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL, 0) & ~O_NONBLOCK)

        source.setEventHandler { [weak self] in self?.readAvailable() }
        source.setCancelHandler { Darwin.close(descriptor) }
        if !isProtected { close() }
        source.resume()
    }

    deinit {
        close()
    }

    public static func connect(to path: String) throws -> UnixSocketConnection {
        var address = try UnixSocketAddress.make(path: path)
        let descriptor = ClosedOnExecSocket.open(family: AF_UNIX)
        guard descriptor >= 0 else { throw UnixSocketError.couldNotOpen(code: errno) }

        let result = UnixSocketAddress.withSocketAddress(&address) { socketAddress, length in
            Darwin.connect(descriptor, socketAddress, length)
        }
        guard result == 0 else {
            let code = errno
            Darwin.close(descriptor)
            throw UnixSocketError.couldNotConnect(path: path, code: code)
        }
        return UnixSocketConnection(descriptor: descriptor)
    }

    public var peerProcessID: pid_t? {
        state.withLock { state -> pid_t? in
            guard state != .closed else { return nil }
            var pid: pid_t = 0
            var length = socklen_t(MemoryLayout<pid_t>.size)
            guard getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERPID, &pid, &length) == 0, pid > 0 else {
                return nil
            }
            return pid
        }
    }

    private enum Reading {
        case arrived
        case nothingYet
        case ended
    }

    private func readAvailable() {
        if receive() == .ended { close() }
    }

    private func receive() -> Reading {
        var chunk = [UInt8](repeating: 0, count: Self.readSize)
        let count = recv(descriptor, &chunk, chunk.count, MSG_DONTWAIT)
        let code = errno
        if count < 0, code == EINTR || code == EAGAIN { return .nothingYet }
        guard count > 0 else { return .ended }
        for line in buffer.take(Data(chunk.prefix(count))) { continuation.yield(line) }
        return .arrived
    }

    private func closeAfterReadingWhatArrived() {
        guard state.withLock({ $0 != .closed }) else { return }
        while receive() == .arrived {}
        close()
    }

    @discardableResult
    public func writeLine(_ text: String) -> Bool {
        var payload = Array(text.utf8)
        if payload.last != UInt8(ascii: "\n") { payload.append(UInt8(ascii: "\n")) }

        return state.withLock { state in
            guard state == .open else { return false }
            guard send(payload) else {
                state = .unwritable
                queue.async { self.closeAfterReadingWhatArrived() }
                return false
            }
            return true
        }
    }

    private func send(_ payload: [UInt8]) -> Bool {
        var offset = 0
        while offset < payload.count {
            let written = payload.withUnsafeBufferPointer { bytes in
                Darwin.write(descriptor, bytes.baseAddress! + offset, bytes.count - offset)
            }
            if written < 0 {
                if errno == EINTR { continue }
                return false
            }
            offset += written
        }
        return true
    }

    public func close() {
        let claimed = state.withLock { state -> Bool in
            if state == .closed { return false }
            state = .closed
            return true
        }
        guard claimed else { return }

        continuation.finish()
        shutdown(descriptor, SHUT_RDWR)
        source.cancel()
    }
}
