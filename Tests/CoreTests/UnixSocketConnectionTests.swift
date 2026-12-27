import Foundation
import Testing
@testable import Core

@Suite("A connection over the unix socket")
struct UnixSocketConnectionTests {
    private func pair() throws -> (UnixSocketConnection, UnixSocketConnection) {
        var ends: [Int32] = [-1, -1]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends) == 0)
        for end in ends { _ = fcntl(end, F_SETFD, FD_CLOEXEC) }
        return (UnixSocketConnection(descriptor: ends[0]), UnixSocketConnection(descriptor: ends[1]))
    }

    @Test("a line longer than one read arrives whole, and what was written before a close still arrives", .timeLimit(.minutes(1)))
    func aLongLineArrivesWhole() async throws {
        let (writer, reader) = try pair()
        defer { reader.close() }
        let long = String(repeating: "a", count: 300_000)
        writer.writeLine(long)
        writer.writeLine("last")
        writer.close()

        var received: [String] = []
        for await line in reader.lines { received.append(line) }
        #expect(received == [long, "last"])
    }

    @Test("a connection nobody holds any more ends for its peer", .timeLimit(.minutes(1)))
    func aDroppedConnectionEnds() async throws {
        let survivor = try {
            let (_, kept) = try pair()
            return kept
        }()
        defer { survivor.close() }

        var received: [String] = []
        for await line in survivor.lines { received.append(line) }
        #expect(received.isEmpty)
    }
}
