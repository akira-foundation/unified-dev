import Foundation
import Synchronization
import Testing
@testable import Core

@Suite("A terminal starts with its own three descriptors and none of the app's", .tags(.subprocess))
struct TerminalDescriptorTests {
    private final class Opener: Sendable {
        private let opened = Atomic(false)
        private let finished = Atomic(false)

        var hasOpened: Bool { opened.load(ordering: .relaxed) }

        func start() {
            Thread.detachNewThread { [self] in
                while !finished.load(ordering: .relaxed) {
                    let descriptors = (0..<16).map { _ in Darwin.open("/dev/null", O_RDONLY) }
                    opened.store(true, ordering: .relaxed)
                    for descriptor in descriptors where descriptor >= 0 { close(descriptor) }
                }
            }
        }

        func finish() { finished.store(true, ordering: .relaxed) }
    }

    private static let standard: Set<Int32> = [STDIN_FILENO, STDOUT_FILENO, STDERR_FILENO]

    private static func program() throws -> PseudoTerminalChild {
        try PseudoTerminalChild(script: "echo ready; read held")
    }

    private static func path(of descriptor: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(descriptor, F_GETPATH, &buffer) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func lifecycleFiles() -> Set<Int32> {
        HeldDescriptors.all(of: getpid()).filter { path(of: $0)?.contains("/unifieddev-lifecycle-") == true }
    }

    @Test("an agent's output, its lifecycle file and another terminal stay with the app", .timeLimit(.minutes(2)))
    func nothingTheAppHasOpenIsInherited() async throws {
        let agent = StreamingProcess(executable: "/bin/cat", arguments: [])
        try agent.start()
        defer { agent.kill() }
        let spool = AgentLifecycleSpool()
        defer { spool.close() }
        try spool.append(.error(AgentError(message: "stopped")), revision: 1, messageSeq: nil)
        let otherTerminal = posix_openpt(O_RDWR | O_NOCTTY)
        try #require(otherTerminal >= 0)
        defer { close(otherTerminal) }

        let unguarded = try Self.program()
        defer { unguarded.stop() }
        let terminal = try TerminalDescriptors.withheld { try Self.program() }
        defer { terminal.stop() }
        #expect(try await unguarded.firstOutput() == "ready")
        #expect(try await terminal.firstOutput() == "ready")

        let inherited = HeldDescriptors.all(of: unguarded.pid)
        #expect(inherited.contains(otherTerminal))
        #expect(!inherited.isDisjoint(with: Self.lifecycleFiles()))
        #expect(!HeldDescriptors.pipes(of: unguarded.pid).isEmpty)
        #expect(HeldDescriptors.all(of: terminal.pid) == Self.standard)
    }

    @Test("a descriptor opened on another thread during the launch is not inherited either", .timeLimit(.minutes(2)))
    func aDescriptorOpenedMeanwhileIsNotInherited() async throws {
        let opener = Opener()
        opener.start()
        defer { opener.finish() }
        while !opener.hasOpened { try await Task.sleep(for: .milliseconds(1)) }

        var terminals: [PseudoTerminalChild] = []
        defer { terminals.forEach { $0.stop() } }
        for _ in 0..<25 {
            terminals.append(try TerminalDescriptors.withheld { try Self.program() })
        }
        opener.finish()

        for terminal in terminals {
            #expect(try await terminal.firstOutput() == "ready")
            #expect(HeldDescriptors.all(of: terminal.pid) == Self.standard)
        }
    }

    @Test("a program started after a terminal is not affected by the terminal's launch", .timeLimit(.minutes(2)))
    func onlyTheLaunchItselfWithholds() async throws {
        TerminalDescriptors.withheld {}
        let shared = Darwin.open("/dev/null", O_RDONLY)
        try #require(shared >= 0)
        defer { close(shared) }

        let program = try Self.program()
        defer { program.stop() }
        #expect(try await program.firstOutput() == "ready")

        #expect(HeldDescriptors.all(of: program.pid).contains(shared))
        #expect(fcntl(shared, F_GETFD) & FD_CLOEXEC == 0)
    }
}
