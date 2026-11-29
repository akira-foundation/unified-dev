import Foundation
import Testing
@testable import Core

@Suite("Agent launch priority")
struct AgentLaunchPriorityTests {
    static let backgroundCeiling = 4
    static let reportsItsPriority = "/bin/sh -c '/bin/ps -o pri= -p $$'"

    @Test("Background is the default and only an explicit choice turns it off")
    func storedChoice() async {
        #expect(AgentLaunchPriority.stored(nil) == .background)
        #expect(AgentLaunchPriority.stored("1") == .background)
        #expect(AgentLaunchPriority.stored("0") == .normal)
        #expect(AgentLaunchPriority.storedValue(.background) == nil)
        #expect(AgentLaunchPriority.storedValue(.normal) == "0")
        #expect(await AgentLaunchPriority.current(in: nil) == .background)
    }

    @Test("Only a background launch carries a clamp")
    func clamp() {
        #expect(AgentLaunchPriority.background.qualityOfService == .background)
        #expect(AgentLaunchPriority.normal.qualityOfService == .default)
        #expect(AgentLaunchPriority.background.commandPrefix == ["/usr/sbin/taskpolicy", "-c", "background"])
        #expect(AgentLaunchPriority.normal.commandPrefix.isEmpty)
    }

    @Test("A headless background launch holds its grandchild in the background band")
    func headlessGrandchild() async throws {
        let background = try await grandchildPriority(.background)
        let normal = try await grandchildPriority(.normal)
        let unclamped = try await grandchildPriority(nil)
        #expect(background <= Self.backgroundCeiling)
        #expect(normal > Self.backgroundCeiling || unclamped <= Self.backgroundCeiling)
    }

    @Test("An interactive background command holds the agent and its children in the background band")
    func interactiveDescendant() async throws {
        let background = try await interactivePriority(.background)
        let normal = try await interactivePriority(.normal)
        let unclamped = try #require(Int(try await Shell.run("/bin/sh", ["-c", Self.reportsItsPriority]).trimmed))
        #expect(background <= Self.backgroundCeiling)
        #expect(normal > Self.backgroundCeiling || unclamped <= Self.backgroundCeiling)
    }

    private func grandchildPriority(_ priority: AgentLaunchPriority?) async throws -> Int {
        let launch = AgentLaunch(
            executable: "/bin/sh",
            arguments: ["-c", Self.reportsItsPriority + "; exit $?"],
            cwd: FileManager.default.temporaryDirectory.path,
            environment: ["PATH": "/usr/bin:/bin"]
        )
        let process = priority.map { AgentLaunch.start(launch, priority: $0) } ?? StreamingProcess(
            executable: launch.executable, arguments: launch.arguments, cwd: launch.cwd,
            environment: launch.environment, mergeStderr: false
        )
        var output: [String] = []
        for try await line in process.lines { output.append(line) }
        #expect(await process.exitStatus == 0)
        return try #require(output.compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }.first)
    }

    private func interactivePriority(_ priority: AgentLaunchPriority) async throws -> Int {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("unifieddev-priority-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fakeCLI = root.appendingPathComponent("claude")
        try Data("#!/bin/sh\n\(Self.reportsItsPriority)\n".utf8).write(to: fakeCLI)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fakeCLI.path)
        let command = try #require(AgentKind.claudeCode.interactiveCommand(
            directory: root.path, prompt: "", sessionID: .new(), model: "", effort: "", priority: priority
        ))
        #expect(command.contains("'/usr/sbin/taskpolicy' '-c' 'background'") == (priority == .background))
        let result = try await Shell.run("/bin/sh", ["-c", command], env: ["PATH": root.path + ":/usr/bin:/bin"])
        #expect(result.ok, "\(result.stderr)")
        return try #require(Int(result.trimmed))
    }
}
