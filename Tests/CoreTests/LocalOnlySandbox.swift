import Foundation
import Testing
@testable import Core

struct LocalOnlySandbox: Sendable {
    static let killed = SIGKILL

    private let writable: String
    private let readable: String
    private let owner: String

    init(writable: String, readable: String) throws {
        owner = try Self.canonical(FileManager.default.homeDirectoryForCurrentUser.path)
        self.writable = try Self.canonical(writable)
        self.readable = try Self.canonical(readable)
        try #require(!(owner + "/").hasPrefix(self.readable + "/"))
        try #require(!(owner + "/").hasPrefix(self.writable + "/"))
    }

    func confining(_ launch: AgentLaunch, reaching ports: [UInt16]) -> AgentLaunch {
        let allowed = ports.map { "(allow network-outbound (remote ip \"localhost:\($0)\"))" }.joined(separator: "\n")
        let profile = """
        (version 1)
        (allow default)
        (deny mach-lookup)
        (deny job-creation)
        (deny network-outbound)
        (deny network-outbound (remote ip "*:*") (with send-signal SIGKILL))
        (deny network-outbound (literal "/private/var/run/mDNSResponder") (with send-signal SIGKILL))
        \(allowed)
        (deny process-exec* (literal "/usr/bin/security") (literal "/bin/launchctl") (with send-signal SIGKILL))
        (deny file-read-data (subpath (param "OWNER")))
        (allow file-read-data (subpath (param "READABLE")))
        (deny file-write*)
        (allow file-write* (subpath (param "WRITABLE")) (subpath "/dev"))
        """
        let parameters = ["OWNER=" + owner, "READABLE=" + readable, "WRITABLE=" + writable].flatMap { ["-D", $0] }
        return AgentLaunch(
            executable: "/usr/bin/sandbox-exec",
            arguments: parameters + ["-p", profile, launch.executable] + launch.arguments,
            cwd: launch.cwd, environment: launch.environment
        )
    }

    func exitStatus(running command: [String], reaching ports: [UInt16] = []) async throws -> Int32 {
        let launch = AgentLaunch(executable: command[0], arguments: Array(command.dropFirst()), cwd: writable, environment: [:])
        let process = AgentLaunch.spawn(confining(launch, reaching: ports))
        process.closeStdin()
        for try await _ in process.lines {}
        return await process.exitStatus
    }

    static func canonical(_ path: String) throws -> String {
        let resolved = try #require(realpath(path, nil))
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
