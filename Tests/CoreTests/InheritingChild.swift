import Darwin

struct InheritingChild {
    private let pid: pid_t

    init(sleepingFor seconds: Int) throws {
        var launched: pid_t = 0
        var arguments = ["/bin/sleep", String(seconds)].map { strdup($0) } + [nil]
        defer { arguments.forEach { free($0) } }
        let status = posix_spawn(&launched, "/bin/sleep", nil, nil, &arguments, environ)
        guard status == 0 else { throw LaunchFailure(status: status) }
        pid = launched
    }

    struct LaunchFailure: Error {
        let status: Int32
    }

    func stop() {
        kill(pid, SIGKILL)
        waitpid(pid, nil, 0)
    }
}
