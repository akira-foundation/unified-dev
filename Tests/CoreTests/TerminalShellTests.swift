import Foundation
import Testing
@testable import Core

@Suite("A closed terminal's shell")
struct TerminalShellTests {
    private static let stubborn = "trap '' HUP TERM; echo ready; while :; do /bin/sleep 0.05; done"
    private static let patient = "echo ready; exec /bin/sleep 60"

    @Test("a shell is collected once it is hung up and finished", arguments: [patient, stubborn])
    func closingCollects(script: String) async throws {
        let child = try PseudoTerminalChild(script: script)
        defer { child.stop() }
        try #require(child.waitForOutput())
        let shell = TerminalShell(pid: child.pid)

        shell.hangUp()
        shell.finish()

        #expect(await child.becomes(.collected))
    }

    @Test("a shell is asked to leave before it is made to")
    func hangingUpAsksFirst() async throws {
        let child = try PseudoTerminalChild(
            script: "trap 'echo hup' HUP; trap 'echo term' TERM; echo ready; while :; do /bin/sleep 0.05; done"
        )
        defer { child.stop() }
        try #require(child.prints(["ready"]))

        TerminalShell(pid: child.pid).hangUp()

        #expect(child.prints(["hup", "term"]))
    }

    @Test("a shell is collected only once")
    func collectingTwiceWaitsOnce() async throws {
        let child = try PseudoTerminalChild(script: "exit 3")
        defer { child.stop() }
        let shell = TerminalShell(pid: child.pid)

        let first = shell.collect()
        let second = shell.collect()

        #expect(first)
        #expect(!second)
        #expect(await child.becomes(.collected))
    }

    @Test("a shell nobody closed is collected when its terminal goes away")
    func droppingCollects() async throws {
        let child = try PseudoTerminalChild(script: "exit 3")
        defer { child.stop() }
        var shell: TerminalShell? = TerminalShell(pid: child.pid)
        try #require(await child.becomes(.zombie))
        #expect(shell?.pid == child.pid)

        shell = nil

        #expect(await child.becomes(.collected))
    }

    @Test("a shell that exits by itself is collected")
    func exitingCollects() async throws {
        let child = try PseudoTerminalChild(script: "exit 3")
        defer { child.stop() }
        try #require(await child.becomes(.zombie))
        let shell = TerminalShell(pid: child.pid)

        shell.collect()

        #expect(await child.becomes(.collected))
    }

    @Test("collecting neither waits for a live shell nor ends it")
    func collectingLeavesALiveShellRunning() async throws {
        let child = try PseudoTerminalChild(script: Self.patient)
        defer { child.stop() }
        try #require(child.waitForOutput())
        let shell = TerminalShell(pid: child.pid)

        shell.collect()
        #expect(child.state == .running)

        kill(child.pid, SIGKILL)
        #expect(await child.becomes(.collected))
    }

    @Test("closing one shell leaves another ended child for its owner")
    func otherChildrenKeepTheirStatus() async throws {
        let other = try PseudoTerminalChild(script: "exit 7")
        defer { other.stop() }
        let child = try PseudoTerminalChild(script: Self.patient)
        defer { child.stop() }
        try #require(await other.becomes(.zombie))
        try #require(child.waitForOutput())

        let shell = TerminalShell(pid: child.pid)
        shell.hangUp()
        shell.finish()
        try #require(await child.becomes(.collected))

        var status: Int32 = 0
        #expect(waitpid(other.pid, &status, WNOHANG) == other.pid)
        #expect(TerminalExit(waitStatus: status) == .exited(7))
    }

    @Test("a process that left the shell's group outlives the terminal")
    func detachedProcessSurvives() async throws {
        let script = "set -m; /usr/bin/nohup /bin/sleep 60 >/dev/null 2>&1 & echo $!; exec /bin/sleep 60"
        let child = try PseudoTerminalChild(script: script)
        defer { child.stop() }
        let line = try #require(child.waitForOutput())
        let detached = try #require(pid_t(line))
        defer { kill(detached, SIGKILL) }
        try #require(getpgid(detached) == detached)
        try #require(await PseudoTerminalChild.process(detached, runs: "/bin/sleep"))

        let shell = TerminalShell(pid: child.pid)
        shell.hangUp()
        shell.finish()
        try #require(await child.becomes(.collected))

        #expect(PseudoTerminalChild.program(of: detached) == "/bin/sleep")
    }
}
