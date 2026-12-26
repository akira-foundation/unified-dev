import Foundation
import Testing
@testable import Core

@Suite("Writing to a connection whose other end has gone is an ordinary error", .scratchDirectory)
struct SocketWriteProtectionTests {
    private func requireGone(peerOf descriptor: Int32) throws {
        var entry = pollfd(fd: descriptor, events: Int16(POLLHUP), revents: 0)
        let deadline = ContinuousClock.now + .seconds(10)
        while entry.revents & Int16(POLLHUP) == 0, ContinuousClock.now < deadline { poll(&entry, 1, 1) }
        try #require(entry.revents & Int16(POLLHUP) != 0)
    }

    private func acceptedAfterItsCallerLeft(having sent: String = "") throws -> Int32 {
        let path = (TestProcessScratch.root as NSString)
            .appendingPathComponent("early-\(UUID().uuidString.prefix(8)).sock")
        var address = try UnixSocketAddress.make(path: path)
        let listener = ClosedOnExecSocket.open(family: AF_UNIX)
        try #require(listener >= 0)
        defer {
            close(listener)
            unlink(path)
        }
        let bound = UnixSocketAddress.withSocketAddress(&address) { bind(listener, $0, $1) }
        try #require(bound == 0)
        try #require(listen(listener, 1) == 0)

        let caller = ClosedOnExecSocket.open(family: AF_UNIX)
        try #require(caller >= 0)
        let connected = UnixSocketAddress.withSocketAddress(&address) { connect(caller, $0, $1) }
        let bytes = Array(sent.utf8)
        let written = write(caller, bytes, bytes.count)
        close(caller)
        try #require(connected == 0)
        try #require(written == bytes.count)

        let accepted = ClosedOnExecSocket.accept(on: listener)
        try #require(accepted >= 0)
        try requireGone(peerOf: accepted)
        return accepted
    }

    @Test("a socket is protected from the moment it is opened", arguments: [AF_UNIX, AF_INET])
    func protectedWhenOpened(family: Int32) throws {
        let opened = ClosedOnExecSocket.open(family: family)
        try #require(opened >= 0)
        defer { close(opened) }
        #expect(fcntl(opened, F_GETNOSIGPIPE) == 1)
    }

    @Test("a connection that closed before it was accepted is protected, and a write to it fails")
    func closedBeforeAccepted() throws {
        let accepted = try acceptedAfterItsCallerLeft()
        defer { close(accepted) }
        try #require(fcntl(accepted, F_GETNOSIGPIPE) == 1)

        let written = write(accepted, "x", 1)
        let code = errno
        #expect(written == -1)
        #expect(code == EPIPE)
    }

    @Test("what a caller sent before it left still arrives", .timeLimit(.minutes(1)))
    func whatWasSentArrives() async throws {
        let connection = UnixSocketConnection(descriptor: try acceptedAfterItsCallerLeft(having: "hello\n"))
        defer { connection.close() }

        var received: [String] = []
        for await line in connection.lines { received.append(line) }
        #expect(received == ["hello"])
    }

    @Test("a connection that cannot be protected is closed rather than used", .timeLimit(.minutes(1)))
    func unprotectedIsClosed() async throws {
        var ends: [Int32] = [-1, -1]
        try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends) == 0)
        for end in ends { _ = fcntl(end, F_SETFD, FD_CLOEXEC) }
        try #require(write(ends[1], "unread\n", 7) == 7)
        close(ends[1])
        try requireGone(peerOf: ends[0])
        try #require(fcntl(ends[0], F_SETNOSIGPIPE, 1) == -1)

        let connection = UnixSocketConnection(descriptor: ends[0])
        var received: [String] = []
        for await line in connection.lines { received.append(line) }
        #expect(received.isEmpty)
    }
}
