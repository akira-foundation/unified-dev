import Foundation
import Synchronization
import Testing
@testable import Core

@Suite("A program started in a terminal holds none of the app's sockets", .tags(.subprocess), .scratchDirectory)
struct SocketInheritanceTests {
    private final class Bridge: Sendable {
        let path: String
        let listener: UnixSocketListener
        let caller: UnixSocketConnection
        private let accepted: Mutex<[UnixSocketConnection]>

        init() async throws {
            let path = (TestProcessScratch.root as NSString)
                .appendingPathComponent("inherit-\(UUID().uuidString.prefix(8)).sock")
            let (connections, arrival) = AsyncStream.makeStream(of: UnixSocketConnection.self)
            self.path = path
            listener = try UnixSocketListener(path: path) { arrival.yield($0) }
            caller = try UnixSocketConnection.connect(to: path)
            var arrivals = connections.makeAsyncIterator()
            accepted = Mutex([try #require(await arrivals.next())])
        }

        func closeAccepted() {
            accepted.withLock { $0.forEach { $0.close() } }
        }

        func close() {
            closeAccepted()
            caller.close()
            listener.stop()
        }
    }

    @Test("the listening, accepted and connecting ends close when another program is executed", .timeLimit(.minutes(1)))
    func everyEndClosesOnExec() async throws {
        let bridge = try await Bridge()
        defer { bridge.close() }

        let sockets = OpenSocket.all(at: bridge.path)
        let listening = try #require(sockets.first { $0.isListening })
        let connecting = try #require(sockets.first { $0.isConnecting })
        let accepted = try #require(sockets.first { !$0.isListening && !$0.isConnecting })
        #expect(sockets.count == 3)
        #expect(listening.closesOnExec)
        #expect(connecting.closesOnExec)
        #expect(accepted.closesOnExec)
    }

    @Test("a loopback listener closes when another program is executed")
    func loopbackClosesOnExec() throws {
        let listener = try #require(LoopbackListener.open(backlog: 1))
        defer { close(listener.descriptor) }
        #expect(fcntl(listener.descriptor, F_GETFD) & FD_CLOEXEC != 0)
    }

    @Test("a terminal opened during a connection receives none of its sockets", .timeLimit(.minutes(1)))
    func aTerminalReceivesNoSocket() async throws {
        let bridge = try await Bridge()
        defer { bridge.close() }
        let sockets = Set(OpenSocket.all(at: bridge.path).map(\.descriptor))
        try #require(sockets.count == 3)
        let inheritable = socket(AF_UNIX, SOCK_STREAM, 0)
        try #require(inheritable >= 0)
        defer { close(inheritable) }

        let terminal = try InheritingChild(sleepingFor: 60)
        defer { terminal.stop() }
        await waitUntil("the terminal runs its program") { terminal.isRunningItsProgram }

        let held = terminal.sockets
        #expect(held.contains(inheritable))
        #expect(held.isDisjoint(with: sockets))
    }

    @Test("a connection the app closes ends for its caller although a terminal holds a copy of it", .timeLimit(.minutes(1)))
    func aClosedConnectionEnds() async throws {
        let bridge = try await Bridge()
        defer { bridge.close() }
        let accepted = try #require(OpenSocket.all(at: bridge.path).first { !$0.isListening && !$0.isConnecting })
        try #require(fcntl(accepted.descriptor, F_SETFD, 0) == 0)
        let terminal = try InheritingChild(sleepingFor: 30)
        defer { terminal.stop() }
        await waitUntil("the terminal runs its program") { terminal.isRunningItsProgram }
        try #require(terminal.sockets.contains(accepted.descriptor))

        let closedAt = ContinuousClock.now
        bridge.closeAccepted()
        for await _ in bridge.caller.lines {}
        #expect(ContinuousClock.now - closedAt < .seconds(20))
    }
}
