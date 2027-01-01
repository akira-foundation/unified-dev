import Foundation
import Synchronization
import Testing
@testable import Core

@Suite("A connection over the unix socket keeps to its limits")
struct UnixSocketLimitsTests {
    private final class Notes: Sendable {
        private let kept = Mutex<[String]>([])
        func add(_ text: String) { kept.withLock { $0.append(text) } }
        var all: [String] { kept.withLock { $0 } }
    }

    private final class Flag: Sendable {
        private let isRaised = Mutex(true)
        var isLowered: Bool { isRaised.withLock { !$0 } }
        func lower() -> Bool {
            isRaised.withLock { isRaised in
                defer { isRaised = false }
                return isRaised
            }
        }
    }

    private final class OneThread: TaskExecutor {
        private let queue = DispatchQueue(label: "io.akira.unifieddev.tests.one-thread")

        func enqueue(_ job: consuming ExecutorJob) {
            let job = UnownedJob(job)
            queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
        }
    }

    private struct Ends {
        let connection: UnixSocketConnection
        let peer: Int32
        let notes = Notes()
        private let isPeerOpen = Flag()

        init(_ limits: UnixSocketLimits) throws {
            var ends: [Int32] = [-1, -1]
            try #require(socketpair(AF_UNIX, SOCK_STREAM, 0, &ends) == 0)
            for end in ends { _ = fcntl(end, F_SETFD, FD_CLOEXEC) }
            _ = ClosedOnExecSocket.failsWritesQuietly(ends[1])
            peer = ends[1]
            connection = UnixSocketConnection(descriptor: ends[0], limits: limits, note: notes.add)
        }

        func send(_ text: String) {
            let bytes = Array(text.utf8)
            _ = write(peer, bytes, bytes.count)
        }

        var hasEnded: Bool {
            var entry = pollfd(fd: peer, events: Int16(POLLHUP), revents: 0)
            poll(&entry, 1, 0)
            return entry.revents & Int16(POLLHUP) != 0
        }

        func hangUp() {
            if isPeerOpen.lower() { Darwin.close(peer) }
        }

        func finish() {
            hangUp()
            connection.close()
        }
    }

    private static let large = String(repeating: "a", count: 1_000_000)

    private func startWriting(on ends: Ends) async throws -> Task<Bool, Never> {
        let connection = ends.connection
        let writing = Task { await connection.deliver(Self.large) }
        await waitUntil("the write has filled the socket") {
            var waiting: Int32 = 0
            return ioctl(ends.peer, UInt(0x4004_667F), &waiting) == 0 && waiting > 0
        }
        try await Task.sleep(for: .milliseconds(50))
        return writing
    }

    @Test("closing does not wait for a write nobody is reading", .timeLimit(.minutes(1)))
    func closingDoesNotWait() async throws {
        let ends = try Ends(.none)
        let writing = try await startWriting(on: ends)
        let connection = ends.connection
        let closed = Mutex(false)
        Thread.detachNewThread {
            connection.close()
            closed.withLock { $0 = true }
        }
        await waitUntil("the connection closes", within: .seconds(5)) { closed.withLock { $0 } }
        ends.finish()
        #expect(await writing.value == false)
    }

    @Test("a write nobody reads is given up, noted, and closes the connection", .timeLimit(.minutes(1)))
    func aWriteIsGivenUp() async throws {
        let ends = try Ends(UnixSocketLimits(write: .milliseconds(200)))
        defer { ends.finish() }
        let writing = try await startWriting(on: ends)
        await waitUntil("the connection is cut", within: .seconds(8)) { ends.hasEnded && !ends.notes.all.isEmpty }
        if !ends.hasEnded { ends.hangUp() }
        #expect(await writing.value == false)
        #expect(ends.notes.all.count == 1)
        #expect(ends.notes.all.first?.contains(UnixSocketBreach.notReading.rawValue) == true)
    }

    @Test("a reader that takes a little at a time does not extend the limit", .timeLimit(.minutes(1)))
    func tricklingDoesNotExtendTheLimit() async throws {
        let ends = try Ends(UnixSocketLimits(write: .milliseconds(300)))
        defer { ends.finish() }
        let connection = ends.connection
        let writing = Task { await connection.deliver(Self.large) }
        await waitUntil("the connection ends", within: .seconds(5)) {
            var room = [UInt8](repeating: 0, count: 4_096)
            _ = recv(ends.peer, &room, room.count, MSG_DONTWAIT)
            return ends.notes.all.count == 1
        }
        if ends.notes.all.isEmpty { ends.hangUp() }
        #expect(await writing.value == false)
    }

    @Test("a write that is read arrives whole however large it is", .timeLimit(.minutes(1)))
    func aReadWriteArrives() async throws {
        let ends = try Ends(.served)
        defer { ends.connection.close() }
        let reader = UnixSocketConnection(descriptor: ends.peer)
        defer { reader.close() }
        let image = String(repeating: "a", count: BridgeToolImage.maximumBytes * 4 / 3 + 1_024)
        let connection = ends.connection
        let writing = Task { await connection.deliver(image) }
        var lines = reader.lines.makeAsyncIterator()
        #expect(await lines.next()?.utf8.count == image.utf8.count)
        #expect(await writing.value)
    }

    @Test("a line that never ends closes the connection once it is too long", .timeLimit(.minutes(1)))
    func anEndlessLine() async throws {
        let ends = try Ends(UnixSocketLimits(lineBytes: 1_000))
        defer { ends.finish() }
        ends.send(String(repeating: "a", count: 1_001))
        await waitUntil("the connection is cut", within: .seconds(8)) { ends.hasEnded && !ends.notes.all.isEmpty }
        #expect(ends.notes.all.count == 1)
        #expect(ends.notes.all.first?.contains(UnixSocketBreach.lineTooLong.rawValue) == true)
    }

    @Test("a finished line is held to the same length, and one at the limit is taken", .timeLimit(.minutes(1)))
    func aFinishedLine() async throws {
        let ends = try Ends(UnixSocketLimits(lineBytes: 1_000))
        defer { ends.finish() }
        let fits = String(repeating: "a", count: 1_000)
        ends.send(fits + "\n")
        var lines = ends.connection.lines.makeAsyncIterator()
        #expect(await lines.next() == fits)
        #expect(!ends.hasEnded)
        ends.send(fits + "a\n")
        await waitUntil("the connection is cut", within: .seconds(8)) { ends.hasEnded && !ends.notes.all.isEmpty }
        #expect(ends.notes.all.count == 1)
    }

    @Test("requests nobody has read are limited by number and by size", .timeLimit(.minutes(1)), arguments: [
        (UnixSocketLimits(queuedLines: 3), "a\na\na\n"),
        (UnixSocketLimits(queuedBytes: 3), "a\naa\n"),
    ])
    func theQueue(limits: UnixSocketLimits, fits: String) async throws {
        let ends = try Ends(limits)
        defer { ends.finish() }
        ends.send(fits)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!ends.hasEnded)
        ends.send("a\n")
        await waitUntil("the connection is cut", within: .seconds(8)) { ends.hasEnded && !ends.notes.all.isEmpty }
        #expect(ends.notes.all.first?.contains(UnixSocketBreach.queueTooLong.rawValue) == true)
    }

    @Test("requests that are read do not add up", .timeLimit(.minutes(1)))
    func readRequestsDoNotAddUp() async throws {
        let ends = try Ends(UnixSocketLimits(queuedLines: 3, queuedBytes: 9))
        defer { ends.finish() }
        var lines = ends.connection.lines.makeAsyncIterator()
        for turn in 0..<50 {
            ends.send("aaa\nbbb\nccc\n")
            for expected in ["aaa", "bbb", "ccc"] {
                let line = await lines.next()
                try #require(line == expected, "turn \(turn)")
            }
        }
        #expect(ends.notes.all.isEmpty)
    }

    @Test("a connection that says nothing, or never finishes its first line, is closed",
          .timeLimit(.minutes(1)), arguments: ["", "{\"version\":"])
    func aSilentConnection(said: String) async throws {
        let ends = try Ends(UnixSocketLimits(firstLine: .seconds(1)))
        defer { ends.finish() }
        if !said.isEmpty { ends.send(said) }
        await waitUntil("the connection is cut", within: .seconds(8)) { ends.hasEnded && !ends.notes.all.isEmpty }
        #expect(ends.notes.all.count == 1)
        #expect(ends.notes.all.first?.contains(UnixSocketBreach.silent.rawValue) == true)
    }

    @Test("blank lines do not count as saying something", .timeLimit(.minutes(1)))
    func blankLines() async throws {
        let ends = try Ends(UnixSocketLimits(firstLine: .milliseconds(300)))
        defer { ends.finish() }
        let peer = ends.peer
        let isCut = Mutex(false)
        Thread.detachNewThread {
            let blank = [UInt8](repeating: UInt8(ascii: "\n"), count: 4_096)
            while write(peer, blank, blank.count) > 0 {}
            isCut.withLock { $0 = true }
        }
        await waitUntil("the connection is cut", within: .seconds(8)) { isCut.withLock { $0 } }
        await waitUntil("the cut is noted") { !ends.notes.all.isEmpty }
    }

    @Test("a write nobody reads does not hold the thread its task runs on", .timeLimit(.minutes(1)))
    func aStalledWriteHoldsUpNobody() async throws {
        let ends = try Ends(.none)
        defer { ends.finish() }
        let connection = ends.connection
        let thread = OneThread()
        let writing = Task(executorPreference: thread) { await connection.deliver(Self.large) }
        let another = Flag()
        Task(executorPreference: thread) { _ = another.lower() }
        await waitUntil("another task on that thread runs") { another.isLowered }
        ends.hangUp()
        #expect(await writing.value == false)
    }

    @Test("a connection that has spoken may then stay quiet", .timeLimit(.minutes(1)))
    func aQuietConnection() async throws {
        let ends = try Ends(UnixSocketLimits(firstLine: .seconds(1)))
        defer { ends.finish() }
        ends.send("hello\n")
        try await Task.sleep(for: .milliseconds(1_800))
        #expect(!ends.hasEnded)
        ends.send("still here\n")
        var lines = ends.connection.lines.makeAsyncIterator()
        #expect(await lines.next() == "hello")
        #expect(await lines.next() == "still here")
        #expect(ends.notes.all.isEmpty)
    }
}
