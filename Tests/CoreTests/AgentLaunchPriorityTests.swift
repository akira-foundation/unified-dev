import Foundation
import Testing
@testable import Core

@Suite("Agent launch priority", .serialized)
struct AgentLaunchPriorityTests {
    static let backgroundCeiling = 4
    static let reportsItsPriority = "/bin/sh -c '/bin/ps -o pri= -p $$'"

    @Test("Normal is the default and only an explicit choice turns the background on")
    func storedChoice() async {
        #expect(AgentLaunchPriority.stored(nil) == .normal)
        #expect(AgentLaunchPriority.stored("0") == .normal)
        #expect(AgentLaunchPriority.stored("") == .normal)
        #expect(AgentLaunchPriority.stored("1") == .background)
        #expect(AgentLaunchPriority.storedValue(.background) == "1")
        #expect(AgentLaunchPriority.storedValue(.normal) == "0")
        #expect(await AgentLaunchPriority.current(in: nil) == .normal)
    }

    @Test("The setting is named for what it gives and its footer states the cost")
    func settingCopy() {
        #expect(AgentLaunchPriority.settingTitle == "Give my apps priority over agents")
        #expect(AgentLaunchPriority.settingFooter == "Agents and everything they run, such as builds and tests, use only what your other apps leave free. Your Mac stays responsive, but agents take much longer to finish.")
    }

    @Test("Nothing chosen yet launches at normal priority")
    func chosenDefault() {
        #expect(AgentLaunchPriority.chosen == .normal)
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

    @Test("A stored choice survives the store and comes back as the priority it named")
    func storeRoundTrip() async throws {
        let store = try makeTestStore("launch-priority")
        #expect(await AgentLaunchPriority.current(in: store) == .normal)
        try await store.setSetting(AgentLaunchPriority.settingKey, AgentLaunchPriority.storedValue(.background))
        #expect(await AgentLaunchPriority.current(in: store) == .background)
        try await store.setSetting(AgentLaunchPriority.settingKey, AgentLaunchPriority.storedValue(.normal))
        #expect(await AgentLaunchPriority.current(in: store) == .normal)
    }

    @Test("A store with nothing saved launches at normal priority and one saved as on stays on")
    func storedDefaultAndExplicitOn() async throws {
        let untouched = try makeTestStore("launch-priority-untouched")
        #expect(try await untouched.setting(AgentLaunchPriority.settingKey) == nil)
        #expect(await AgentLaunchPriority.current(in: untouched) == .normal)
        let chosen = try makeTestStore("launch-priority-on")
        try await chosen.setSetting(AgentLaunchPriority.settingKey, "1")
        #expect(await AgentLaunchPriority.current(in: chosen) == .background)
    }

    @Test("Every headless spawner launches under the chosen priority", arguments: [
        AgentLaunch.spawn, AgentRunner.spawn, CodexClient.spawn, ACPClient.spawn
    ])
    func spawnersFollowTheChoice(spawn: @Sendable (AgentLaunch) -> any AgentProcessing) async throws {
        let unclamped = try await grandchildPriority(nil)
        let normal = try await priority(of: spawn(Self.waitingLaunch))
        let background = try await choosingBackground { try await priority(of: spawn(Self.waitingLaunch)) }
        #expect(background <= Self.backgroundCeiling)
        #expect(normal == unclamped)
    }

    @Test("An interactive command left to its default carries the chosen priority")
    func interactiveDefaultFollowsTheChoice() async throws {
        let launch = {
            try #require(AgentKind.claudeCode.interactiveCommand(
                directory: "/tmp", prompt: "", sessionID: .new(), model: "", effort: ""
            ))
        }
        let normal = try launch()
        let background = try await choosingBackground { try launch() }
        #expect(!normal.contains("taskpolicy"))
        #expect(background.contains("'/usr/sbin/taskpolicy' '-c' 'background'"))
    }

    @Test("A captured run asked for the background holds its grandchild there")
    func capturedRun() async throws {
        let background = try await Shell.run(
            "/bin/sh", ["-c", Self.reportsItsPriority + "; exit $?"], qualityOfService: .background
        )
        #expect(try #require(Int(background.trimmed)) <= Self.backgroundCeiling)
    }

    @Test("The Antigravity quota probe runs under the chosen priority", .timeLimit(.minutes(10)))
    func antigravityQuotaProbe() async throws {
        let result = try await choosingBackground {
            try #require(await AntigravityQuotaSource.shell(timeout: nil)(
                "/bin/sh", ["-c", Self.reportsItsPriority + "; exit $?"], FileManager.default.temporaryDirectory.path
            ))
        }
        #expect(try #require(Int(result.trimmed)) <= Self.backgroundCeiling)
    }

    @Test("The Antigravity model list runs under the chosen priority", .timeLimit(.minutes(10)))
    func antigravityModelList() async throws {
        let script = try Self.reportingScript("agy")
        defer { try? FileManager.default.removeItem(at: script.deletingLastPathComponent()) }
        let result = try await choosingBackground { try await AntigravityModelList.run(script.path, timeout: nil) }
        #expect(try #require(Int(result.trimmed)) <= Self.backgroundCeiling)
    }

    @Test("A prepared terminal launch writes the clamp into its launch file", arguments: [nil, "native-session"])
    func preparedLaunchFile(resuming: String?) async throws {
        try await choosingBackground { try writesClamp(resuming: resuming) }
    }

    private func writesClamp(resuming: String?) throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("unifieddev-priority-\(UUID())")
        defer { try? FileManager.default.removeItem(at: base) }
        let sessionID = SessionID.new()
        _ = try #require(try AgentKind.claudeCode.prepareInteractiveCommand(
            directory: "/tmp", prompt: "", sessionID: sessionID, model: "", effort: "",
            resuming: resuming, base: base
        ))
        let folder = try AgentKind.interactiveLaunchDirectory(sessionID: sessionID, base: base)
        let file = folder.appendingPathComponent(resuming == nil ? "start.sh" : "resume.sh")
        let script = try String(contentsOf: file, encoding: .utf8)
        #expect(script.contains("'/usr/sbin/taskpolicy' '-c' 'background'"))
    }

    private func choosingBackground<T>(_ body: () async throws -> T) async rethrows -> T {
        AgentLaunchPriority.choose(.background)
        defer { AgentLaunchPriority.choose(.normal) }
        return try await body()
    }

    static func reportingScript(_ name: String) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("unifieddev-priority-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let script = root.appendingPathComponent(name)
        try Data("#!/bin/sh\n\(reportsItsPriority)\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        return script
    }

    static let waitingLaunch = AgentLaunch(
        executable: "/bin/sh",
        arguments: ["-c", "/bin/sh -c 'echo $$; read -r answer'; exit $?"],
        cwd: FileManager.default.temporaryDirectory.path,
        environment: ["PATH": "/usr/bin:/bin"]
    )

    private func grandchildPriority(_ priority: AgentLaunchPriority?) async throws -> Int {
        let launch = Self.waitingLaunch
        let process = priority.map { AgentLaunch.start(launch, priority: $0) } ?? StreamingProcess(
            executable: launch.executable, arguments: launch.arguments, cwd: launch.cwd,
            environment: launch.environment, mergeStderr: false
        )
        return try await self.priority(of: process)
    }

    private func priority(of process: any AgentProcessing) async throws -> Int {
        var priority: Int?
        for try await line in process.lines {
            guard let grandchild = pid_t(line.trimmingCharacters(in: .whitespaces)) else { continue }
            priority = ProcessBasePriority.of(grandchild)
            process.writeLine("")
        }
        #expect(await process.exitStatus == 0)
        return try #require(priority)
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
