import Foundation

struct SpawnedChild {
    let pid: pid_t
    private(set) var terminationStatus: Int32?

    var isRunning: Bool { terminationStatus == nil }

    static func launch(
        executable: String, arguments: [String], environment: [String: String], cwd: String?,
        qualityOfService: QualityOfService, standardInput: Int32, standardOutput: Int32, standardError: Int32
    ) throws -> SpawnedChild {
        var actions = posix_spawn_file_actions_t(nil as OpaquePointer?)
        var attributes = posix_spawnattr_t(nil as OpaquePointer?)
        try check(posix_spawn_file_actions_init(&actions), executable)
        defer { posix_spawn_file_actions_destroy(&actions) }
        try check(posix_spawnattr_init(&attributes), executable)
        defer { posix_spawnattr_destroy(&attributes) }

        for (descriptor, target) in [(standardInput, STDIN_FILENO), (standardOutput, STDOUT_FILENO), (standardError, STDERR_FILENO)] {
            try check(posix_spawn_file_actions_adddup2(&actions, descriptor, target), executable)
        }
        if let cwd {
            var status = stat()
            let found = stat(cwd, &status) == 0
            guard found, status.st_mode & S_IFMT == S_IFDIR else {
                throw ShellFailure.pipe(
                    command: executable, operation: "enter the working directory \(cwd)", code: found ? ENOTDIR : errno
                )
            }
            try check(posix_spawn_file_actions_addchdir(&actions, cwd), executable)
        }

        let flags = POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT
        try check(posix_spawnattr_setflags(&attributes, Int16(flags)), executable)
        try check(posix_spawnattr_setpgroup(&attributes, 0), executable)
        var everySignal = sigset_t()
        var noSignal = sigset_t()
        sigfillset(&everySignal)
        sigemptyset(&noSignal)
        try check(posix_spawnattr_setsigdefault(&attributes, &everySignal), executable)
        try check(posix_spawnattr_setsigmask(&attributes, &noSignal), executable)
        if let qos = qosClass(qualityOfService) {
            try check(posix_spawnattr_set_qos_class_np(&attributes, qos), executable)
        }

        let argv = cStrings([executable] + arguments)
        let envp = cStrings(environment.map { "\($0.key)=\($0.value)" })
        defer {
            for pointer in argv + envp { free(pointer) }
        }
        var pid: pid_t = 0
        try check(posix_spawn(&pid, executable, &actions, &attributes, argv + [nil], envp + [nil]), executable)
        return SpawnedChild(pid: pid)
    }

    func stillRunning() -> Bool {
        guard isRunning else { return false }
        var info = siginfo_t()
        guard waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT) == 0 else { return errno == EINTR }
        return info.si_pid == 0
    }

    mutating func waitUntilExit() {
        while isRunning {
            var status: Int32 = 0
            let reaped = waitpid(pid, &status, 0)
            if reaped == pid { terminationStatus = Self.exitCode(status) }
            if reaped < 0, errno != EINTR { terminationStatus = -1 }
        }
    }

    static func exitCode(_ status: Int32) -> Int32 {
        switch TerminalExit(waitStatus: status) {
        case .exited(let code): code
        case .killed(let signal): signal
        case .unknown: -1
        }
    }

    static func qosClass(_ quality: QualityOfService) -> qos_class_t? {
        switch quality {
        case .userInteractive: QOS_CLASS_USER_INTERACTIVE
        case .userInitiated: QOS_CLASS_USER_INITIATED
        case .utility: QOS_CLASS_UTILITY
        case .background: QOS_CLASS_BACKGROUND
        case .default: nil
        @unknown default: nil
        }
    }

    private static func cStrings(_ strings: [String]) -> [UnsafeMutablePointer<CChar>?] {
        strings.map { strdup($0) }
    }

    private static func check(_ code: Int32, _ executable: String) throws {
        guard code != 0 else { return }
        throw ShellFailure.pipe(command: executable, operation: "start the process", code: code)
    }
}
