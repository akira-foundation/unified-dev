import Foundation
import Testing
@testable import Core

@Suite("A program started beside a command holds none of its pipes", .tags(.subprocess))
struct PipeInheritanceTests {
    @Test("both ends of a pipe the app makes close when another program is executed")
    func bothEndsCloseOnExec() {
        let pipe = Pipe.closedOnExec()
        for handle in [pipe.fileHandleForReading, pipe.fileHandleForWriting] {
            #expect(fcntl(handle.fileDescriptor, F_GETFD) & FD_CLOEXEC != 0)
        }
    }

    @Test("closing an agent's input ends it although a program started later is still running", .timeLimit(.minutes(1)))
    func anAgentSeesItsInputClose() async throws {
        let agent = StreamingProcess(executable: "/bin/cat", arguments: [])
        try agent.start()
        let neighbour = try InheritingChild(sleepingFor: 3_600)
        defer { neighbour.stop() }
        try await neighbour.startsItsProgram()

        agent.closeStdin()
        let status = await withTaskCancellationHandler { await agent.exitStatus } onCancel: { agent.kill() }
        #expect(status == 0)
        #expect(neighbour.isRunningItsProgram)
    }
}
