import Foundation
import Synchronization

public final class UnixSocketConnection: Sendable {
    private static let readSize = 65_536

    private let descriptor: Int32
    private let queue = DispatchQueue(label: "io.akira.unifieddev.bridge.read")
    private let source: any DispatchSourceRead
    private let writing = DispatchQueue(label: "io.akira.unifieddev.bridge.write")
    private let incoming: IncomingLines
    private let writer: SocketWriter
    private let note: @Sendable (String) -> Void
    private let isClosed = Mutex(false)

    public var lines: AsyncStream<String> { incoming.lines }

    init(
        descriptor: Int32,
        limits: UnixSocketLimits = .none,
        note: @escaping @Sendable (String) -> Void = { _ in }
    ) {
        self.descriptor = descriptor
        source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        incoming = IncomingLines(limits: limits)
        let writer = SocketWriter(descriptor: descriptor, limit: limits.write)
        self.writer = writer
        self.note = note

        let isProtected = ClosedOnExecSocket.failsWritesQuietly(descriptor)
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL, 0) | O_NONBLOCK)

        source.setEventHandler { [weak self] in self?.readAvailable() }
        source.setCancelHandler { writer.closeDescriptor() }
        if !isProtected { close() }
        source.resume()
        if let limit = limits.firstLine {
            queue.asyncAfter(deadline: .now() + limit / .seconds(1)) { [weak self] in self?.closeIfSilent() }
        }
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
        isClosed.withLock { isClosed -> pid_t? in
            guard !isClosed else { return nil }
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
        if let breach = incoming.take(Data(chunk.prefix(count))) {
            close(because: breach)
            return .ended
        }
        return .arrived
    }

    private func closeIfSilent() {
        guard !isClosed.withLock({ $0 }), !incoming.hasStarted else { return }
        if receive() == .ended { return close() }
        if !incoming.hasStarted { close(because: .silent) }
    }

    private func closeAfterReadingWhatArrived() {
        guard !isClosed.withLock({ $0 }) else { return }
        while receive() == .arrived {}
        close()
    }

    @discardableResult
    public func writeLine(_ text: String) -> Bool {
        var payload = Array(text.utf8)
        if payload.last != UInt8(ascii: "\n") { payload.append(UInt8(ascii: "\n")) }

        guard !isClosed.withLock({ $0 }) else { return false }
        switch writer.send(payload) {
        case .sent: return true
        case .refused: return false
        case .failed:
            queue.async { self.closeAfterReadingWhatArrived() }
            return false
        case .tookTooLong:
            close(because: .notReading)
            return false
        }
    }

    func deliver(_ text: String) async -> Bool {
        await withCheckedContinuation { continuation in
            writing.async { continuation.resume(returning: self.writeLine(text)) }
        }
    }

    public func close() {
        end()
    }

    private func close(because breach: UnixSocketBreach) {
        let caller = peerProcessID.map { "process \($0)" } ?? "an unknown process"
        if end() { note("bridge closed the connection from \(caller): \(breach.rawValue)") }
    }

    @discardableResult
    private func end() -> Bool {
        let claimed = isClosed.withLock { isClosed -> Bool in
            if isClosed { return false }
            isClosed = true
            return true
        }
        guard claimed else { return false }

        incoming.finish()
        shutdown(descriptor, SHUT_RDWR)
        source.cancel()
        return true
    }
}
