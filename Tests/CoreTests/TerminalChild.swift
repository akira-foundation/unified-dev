import Foundation

struct TerminalChild {
    private static let program = "/bin/sleep"

    private let pid: pid_t
    private let terminal: Int32

    init(sleepingFor seconds: Int) throws {
        let program = strdup(Self.program)
        let duration = strdup(String(seconds))
        let arguments = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>.allocate(capacity: 3)
        arguments[0] = program
        arguments[1] = duration
        arguments[2] = nil
        let variables = environ
        defer {
            arguments.deallocate()
            free(program)
            free(duration)
        }

        var opened: Int32 = -1
        let forked = forkpty(&opened, nil, nil, nil)
        if forked == 0 {
            execve(program, arguments, variables)
            _exit(127)
        }
        guard forked > 0 else { throw LaunchFailure(code: errno) }
        _ = fcntl(opened, F_SETFD, FD_CLOEXEC)
        pid = forked
        terminal = opened
    }

    struct LaunchFailure: Error {
        let code: Int32
    }

    var isRunningItsProgram: Bool {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self) == Self.program
    }

    var descriptors: Set<Int32> { HeldDescriptors.of(pid) }

    func stop() {
        kill(pid, SIGKILL)
        waitpid(pid, nil, 0)
        close(terminal)
    }
}
