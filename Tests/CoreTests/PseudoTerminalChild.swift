import Foundation

struct PseudoTerminalChild {
    struct LaunchFailure: Error {
        let code: Int32
    }

    enum State {
        case running
        case zombie
        case collected
    }

    let pid: pid_t
    private let terminal: Int32

    init(script: String) throws {
        try self.init(["/bin/sh", "-c", script])
    }

    init(_ command: [String]) throws {
        let arguments = command.map { strdup($0) } + [nil]
        let variables = environ
        defer { arguments.forEach { free($0) } }

        var noSignal = sigset_t()
        sigemptyset(&noSignal)
        var opened: Int32 = -1
        let forked = arguments.withUnsafeBufferPointer { vector in
            let child = forkpty(&opened, nil, nil, nil)
            if child == 0 {
                pthread_sigmask(SIG_SETMASK, &noSignal, nil)
                execve(vector[0], vector.baseAddress, variables)
                _exit(127)
            }
            return child
        }
        guard forked > 0 else { throw LaunchFailure(code: errno) }
        _ = fcntl(opened, F_SETFD, FD_CLOEXEC)
        pid = forked
        terminal = opened
    }

    static func program(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    var state: State {
        var info = siginfo_t()
        guard waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) == 0 else { return .collected }
        return info.si_pid == 0 ? .running : .zombie
    }

    func becomes(_ expected: State) async -> Bool {
        await Self.eventually { state == expected }
    }

    static func process(_ pid: pid_t, runs expected: String) async -> Bool {
        await eventually { program(of: pid) == expected }
    }

    private static func eventually(
        within limit: Duration = .seconds(20), _ isMet: () -> Bool
    ) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while !isMet() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }

    func waitForOutput(within limit: Int32 = 20_000) -> String? {
        var ready = pollfd(fd: terminal, events: Int16(POLLIN), revents: 0)
        guard poll(&ready, 1, limit) == 1 else { return nil }
        var buffer = [UInt8](repeating: 0, count: 256)
        let count = read(terminal, &buffer, buffer.count)
        guard count > 0 else { return nil }
        return String(decoding: buffer.prefix(count), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func firstOutput() async throws -> String {
        while true {
            if let output = waitForOutput(within: 0) { return output }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    func prints(_ expected: Set<String>) -> Bool {
        var missing = expected
        while !missing.isEmpty {
            guard let output = waitForOutput() else { return false }
            missing.subtract(output.split(whereSeparator: \.isWhitespace).map(String.init))
        }
        return true
    }

    func stop() {
        if state != .collected {
            kill(pid, SIGKILL)
            waitpid(pid, nil, 0)
        }
        close(terminal)
    }
}
