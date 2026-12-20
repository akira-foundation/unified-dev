import Foundation
import Testing
@testable import Core

@Suite("Launch argument bytes", .tags(.subprocess), .timeLimit(.minutes(1)))
struct LaunchArgumentBytesTests {
    static let values = [ShellArgumentBytesTests.composed, ShellArgumentBytesTests.decomposed]

    static func streamed(_ process: StreamingProcess) async throws -> [UInt8] {
        var output: [String] = []
        for try await line in process.lines { output.append(line) }
        #expect(await process.exitStatus == 0)
        return Array(output.joined(separator: "\n").utf8)
    }

    @Test("An agent argument reaches the child byte for byte", arguments: values)
    func agentArgument(_ branch: String) async throws {
        let process = AgentLaunch.start(AgentLaunch(
            executable: "/bin/sh", arguments: ["-c", "printf %s \"$1\"", "sh", branch],
            cwd: FileManager.default.temporaryDirectory.path, environment: ["PATH": "/usr/bin:/bin"]
        ), priority: .normal)
        #expect(try await Self.streamed(process) == Array(branch.utf8))
    }

    @Test("A setup script environment value reaches the child byte for byte", arguments: values)
    func streamedEnvironment(_ branch: String) async throws {
        let process = StreamingProcess(
            executable: "/bin/sh", arguments: ["-c", "printf %s \"$UD_WORKSPACE_NAME\""],
            environment: ["UD_WORKSPACE_NAME": branch], mergeStderr: false
        )
        #expect(try await Self.streamed(process) == Array(branch.utf8))
    }

    @Test("The language server receives its path and environment byte for byte", arguments: values)
    func languageServer(_ branch: String) async throws {
        let root = try Self.scratch()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let record = root + "/record"
        let server = try Self.script(in: root, named: "server-" + branch, body: """
            printf %s "$0" > "$UD_RECORD.argument"
            printf %s "$1" > "$UD_RECORD.flag"
            printf %s "$UD_BRANCH" > "$UD_RECORD.environment"
            """)
        let language = SourceLanguageServer(environment: ["PATH": "/usr/bin:/bin", "UD_RECORD": record, "UD_BRANCH": branch])
        await #expect {
            try await Shell.$executableLookup.withValue({ _ in server }) {
                _ = try await language.definition(root: root, path: "a.php", text: "<?php", offset: 0, language: .php)
            }
        } throws: { error in
            error is SourceLanguageServerError || Self.isBrokenPipe(error)
        }
        await language.close()
        #expect(Array(try Data(contentsOf: URL(fileURLWithPath: record + ".argument"))) == Array(server.utf8))
        #expect(Array(try Data(contentsOf: URL(fileURLWithPath: record + ".environment"))) == Array(branch.utf8))
        #expect(try String(contentsOfFile: record + ".flag", encoding: .utf8) == "--stdio")
    }

    @Test("A working directory that is gone is named in the failure")
    func missingDirectory() throws {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("ud-gone-\(UUID().uuidString)").path
        let process = StreamingProcess(executable: "/bin/sh", arguments: ["-c", "exit 0"], cwd: missing, mergeStderr: false)
        let failure = #expect(throws: ShellFailure.self) { try process.start() }
        #expect(failure?.description.contains(missing) == true)
        #expect(process.isRunning == false)
    }

    @Test("A working directory that is a file is reported as not a directory")
    func fileAsDirectory() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ud-file-\(UUID().uuidString)").path
        #expect(FileManager.default.createFile(atPath: file, contents: Data()))
        defer { try? FileManager.default.removeItem(atPath: file) }
        let process = StreamingProcess(executable: "/bin/sh", arguments: ["-c", "exit 0"], cwd: file, mergeStderr: false)
        let failure = #expect(throws: ShellFailure.self) { try process.start() }
        #expect(failure?.description == ShellFailure.pipe(
            command: "/bin/sh", operation: "enter the working directory \(file)", code: ENOTDIR
        ).description)
    }

    static func isBrokenPipe(_ error: any Error) -> Bool {
        let reported = error as NSError
        let underlying = reported.userInfo[NSUnderlyingErrorKey] as? NSError
        return reported.code == Int(EPIPE) || (underlying?.domain == NSPOSIXErrorDomain && underlying?.code == Int(EPIPE))
    }

    static func scratch() throws -> String {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("ud-launch-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        return root
    }

    static func script(in root: String, named name: String, body: String) throws -> String {
        let path = root + "/" + name
        guard FileManager.default.createFile(atPath: path, contents: Data("#!/bin/sh\n\(body)\n".utf8)) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path)
        return path
    }
}

@Suite("Launch process groups", .tags(.subprocess), .timeLimit(.minutes(1)))
struct LaunchProcessGroupTests {
    static func died(_ pid: pid_t) async -> Bool {
        for _ in 0..<600 {
            if kill(pid, 0) != 0 { return true }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return false
    }

    static func recordedPID(_ path: String) async throws -> pid_t {
        for _ in 0..<200 {
            if let text = try? String(contentsOfFile: path, encoding: .utf8),
               let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) { return pid }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw CancellationError()
    }

    @Test("A streamed child keeps a process group of its own")
    func streamedGroup() async throws {
        let process = StreamingProcess(
            executable: "/bin/sh", arguments: ["-c", "ps -o pgid= -p $$ | tr -d ' '; echo $$"], mergeStderr: false
        )
        var lines: [String] = []
        for try await line in process.lines { lines.append(line) }
        #expect(lines.count == 2 && lines.first == lines.last)
        #expect(await process.exitStatus == 0)
    }

    @Test("Cancelling the reader of a streamed child kills its group")
    func cancellingKillsTheGroup() async throws {
        let process = StreamingProcess(
            executable: "/bin/sh", arguments: ["-c", "sleep 45 & echo $!; sleep 45"], mergeStderr: false
        )
        let (first, announce) = AsyncStream.makeStream(of: String.self)
        let reader = Task {
            for try await line in process.lines { announce.yield(line) }
        }
        defer { process.kill() }
        var lines = first.makeAsyncIterator()
        let line = await lines.next()
        let grandchild = try #require(line.flatMap { pid_t($0) })
        #expect(kill(grandchild, 0) == 0)
        reader.cancel()
        #expect(await Self.died(grandchild), "the grandchild outlived the cancelled reader")
        #expect(await process.exitStatus == SIGTERM)
    }

    @Test("A group that ignores termination dies when kill follows")
    func killEndsAGroupThatIgnoresTermination() async throws {
        let process = StreamingProcess(
            executable: "/bin/sh", arguments: ["-c", "trap '' TERM; sleep 45 & echo $!; wait"], mergeStderr: false
        )
        defer { process.kill() }
        var lines = process.lines.makeAsyncIterator()
        let line = try await lines.next()
        let grandchild = try #require(line.flatMap { pid_t($0) })
        process.terminate()
        try await Task.sleep(for: .milliseconds(300))
        #expect(kill(grandchild, 0) == 0)
        process.kill()
        #expect(await Self.died(grandchild), "the grandchild outlived kill")
        #expect(await process.exitStatus == SIGKILL)
    }

    @Test("Closing the language server kills its group")
    func languageServerGroup() async throws {
        let root = try LaunchArgumentBytesTests.scratch()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let record = root + "/record"
        let script = try LaunchArgumentBytesTests.script(in: root, named: "server", body: """
            sleep 45 &
            echo $! > "$UD_RECORD.pid"
            exec cat > /dev/null
            """)
        let server = SourceLanguageServer(environment: ["PATH": "/usr/bin:/bin", "UD_RECORD": record])
        let lookup = Task {
            try await Shell.$executableLookup.withValue({ _ in script }) {
                _ = try await server.definition(root: root, path: "a.php", text: "<?php", offset: 0, language: .php)
            }
        }
        defer { Task { await server.close() } }
        let grandchild = try await Self.recordedPID(record + ".pid")
        #expect(kill(grandchild, 0) == 0)
        await server.close()
        #expect(await Self.died(grandchild), "the grandchild outlived the language server")
        await #expect(throws: SourceLanguageServerError.self) { try await lookup.value }
    }

    @Test("A language server group that ignores termination is killed after the grace")
    func languageServerEscalates() async throws {
        let root = try LaunchArgumentBytesTests.scratch()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let record = root + "/record"
        let script = try LaunchArgumentBytesTests.script(in: root, named: "server", body: """
            trap '' TERM
            sleep 45 &
            echo $! > "$UD_RECORD.pid"
            exec sleep 45
            """)
        let server = SourceLanguageServer(environment: ["PATH": "/usr/bin:/bin", "UD_RECORD": record])
        let lookup = Task {
            try await Shell.$executableLookup.withValue({ _ in script }) {
                _ = try await server.definition(root: root, path: "a.php", text: "<?php", offset: 0, language: .php)
            }
        }
        defer { Task { await server.close() } }
        let grandchild = try await Self.recordedPID(record + ".pid")
        await server.close()
        try await Task.sleep(for: .milliseconds(500))
        #expect(kill(grandchild, 0) == 0, "termination is ignored, so only the kill after the grace ends it")
        #expect(await Self.died(grandchild), "the grandchild outlived the kill after the grace")
        await #expect(throws: SourceLanguageServerError.self) { try await lookup.value }
    }
}
