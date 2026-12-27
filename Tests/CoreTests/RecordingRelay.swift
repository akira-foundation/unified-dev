import Foundation
import Synchronization
@testable import Core

final class RecordingRelay: Sendable {
    struct Exchange: Sendable {
        let request: String
        let outcome: LoopbackExchange?
    }

    let port: UInt16
    private let upstream: UInt16
    private let listener: Int32
    private let source: any DispatchSourceRead
    private let state = Mutex((exchanges: [Exchange](), held: [Int32](), pending: 0))

    init?(to upstream: UInt16) {
        guard let opened = LoopbackListener.open(backlog: 64) else { return nil }
        self.upstream = upstream
        listener = opened.descriptor
        port = opened.port
        source = DispatchSource.makeReadSource(fileDescriptor: opened.descriptor, queue: .global())
        source.setEventHandler { [weak self] in self?.acceptOne() }
        source.setCancelHandler { close(opened.descriptor) }
        source.resume()
    }

    deinit {
        source.cancel()
        for client in state.withLock({ $0.held }) { close(client) }
    }

    var exchanges: [Exchange] { state.withLock { $0.exchanges } }

    var isSettled: Bool { state.withLock { $0.pending == 0 } }

    func saw(_ request: String) -> Bool { exchanges.contains { $0.request.hasPrefix(request) } }

    private func acceptOne() {
        let client = accept(listener, nil, nil)
        guard client >= 0 else { return }
        state.withLock { $0.pending += 1 }
        _ = fcntl(client, F_SETFD, FD_CLOEXEC)
        DispatchQueue.global().async { self.relay(client) }
    }

    private func relay(_ client: Int32) {
        var wait = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        var buffer = [UInt8](repeating: 0, count: 1024)
        let received = max(0, recv(client, &buffer, buffer.count, 0))
        let sent = String(decoding: buffer.prefix(received), as: UTF8.self)
        let outcome = LoopbackExchange.send(sent, to: upstream, waiting: .milliseconds(300))
        let request = sent.components(separatedBy: "\r\n").first ?? ""
        let refused = outcome?.wasClosedUnanswered == true
        if refused {
            var reset = linger(l_onoff: 1, l_linger: 0)
            setsockopt(client, SOL_SOCKET, SO_LINGER, &reset, socklen_t(MemoryLayout<linger>.size))
            close(client)
        }
        state.withLock {
            $0.exchanges.append(Exchange(request: request, outcome: outcome))
            if !refused { $0.held.append(client) }
            $0.pending -= 1
        }
    }
}
