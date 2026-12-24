import AppKit
import Core

#if DEBUG
@MainActor
enum StartHoldProbe {
    private static let harness = ProbeHarness(subject: "start-hold")
    static var isRequested: Bool { harness.isRequested }
    static func schedule() { Task { @MainActor in await run() } }

    private static let coldStart: Duration = .seconds(35)
    private static let quietEnds: Duration = .seconds(75)
    private static let startEnds: Duration = .seconds(40)
    private static let closeEnds: Duration = .seconds(8)

    private enum Agent: String, CaseIterable {
        case cold
        case closed
        case missing
    }

    private static func run() async {
        let environment = ProcessInfo.processInfo.environment
        guard Bundle.main.bundleIdentifier?.hasSuffix(".start-hold-probe") == true,
              environment["UD_DB_PATH"]?.isEmpty == false, let folder = environment["ZDOTDIR"] else {
            harness.fail("runs only in the bundle and with the stand-in agent Tools/start-hold-probe.sh makes")
        }
        let window = await harness.columnsWindow()
        guard let app = ProbeHarness.appModel, let store = app.store else { harness.fail("no app store") }
        for _ in 0..<200 where !app.isLoaded { try? await Task.sleep(for: .milliseconds(100)) }
        let found = try? await Shell.check("/bin/zsh", ["-lic", "command -v claude"], cwd: folder).stdout
        guard found?.hasPrefix(folder + "/") == true else {
            harness.fail("a terminal would not find the stand-in agent first, it finds \(found ?? "nothing")")
        }

        var failures: [String] = []
        var report: [String: JSONValue] = [:]
        func check(_ holds: Bool, _ message: String) {
            if !holds { failures.append(message) }
        }
        func photograph(_ name: String) {
            guard let frame = window.contentView?.superview,
                  let bitmap = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { return }
            window.layoutIfNeeded()
            frame.cacheDisplay(in: frame.bounds, to: bitmap)
            let file = URL(fileURLWithPath: harness.outputPath).deletingLastPathComponent()
                .appendingPathComponent("\(name).png")
            try? bitmap.representation(using: .png, properties: [:])?.write(to: file)
        }

        var started: [Agent: Workspace] = [:]
        do {
            let repo = try await makeRepo(in: folder, app: app, store: store)
            for agent in Agent.allCases {
                started[agent] = try await app.startWorkspace(
                    in: repo, prompt: agent.rawValue, opensWith: .claudeCLI,
                    select: agent == .cold, name: agent.rawValue.capitalized
                )
            }
        } catch {
            harness.fail("the workspaces could not be started: \(error)")
        }
        guard let cold = started[.cold], let missing = started[.missing], let closed = started[.closed] else {
            harness.fail("a workspace is missing")
        }
        let clock = ContinuousClock()
        let launched = await waits(upTo: .seconds(30), clock) {
            started.values.allSatisfy { app.model(for: $0).pendingCLILaunches.isEmpty }
        }
        check(launched != nil, "a workspace never launched its agent")
        let launchedAt = clock.now
        let allHeld = started.values.allSatisfy { app.isStarting($0) }
        check(allHeld, "a workspace lost the mark as its terminal was launched")
        photograph("01-all-setting-up")

        if let session = app.model(for: closed).sessions.first {
            await app.model(for: closed).closeSession(session)
        }
        let closing = await waits(upTo: closeEnds, clock) { !app.isStarting(closed) }
        report["secondsUntilAClosedPaneLetGo"] = seconds(closing)
        check(closing != nil, "closing the pane left the mark behind")

        let quiet = await waits(upTo: quietEnds, clock) { !app.isStarting(missing) }
        report["secondsUntilAMissingAgentLetGo"] = seconds(quiet == nil ? nil : clock.now - launchedAt)
        check(quiet != nil, "an agent that never started kept the mark")

        try? await Task.sleep(until: launchedAt + coldStart, clock: clock)
        check(app.isStarting(cold), "a slow agent lost the mark while it was still loading")
        photograph("02-a-slow-agent-still-loading")

        let cue = folder + "/report-now"
        check(FileManager.default.createFile(atPath: cue, contents: nil), "the stand-in agent could not be cued")
        let starting = await waits(upTo: startEnds, clock) { !app.isStarting(cold) }
        report["secondsUntilAStartedAgentLetGo"] = seconds(starting)
        check(starting != nil, "an agent that had started kept the mark")

        try? await Task.sleep(for: .milliseconds(600))
        photograph("03-none-setting-up")

        for workspace in started.values { await TerminalSessionStore.shared.discard(workspaceID: workspace.id) }
        report["wasActive"] = .bool(NSApp.isActive)
        report["passed"] = .bool(failures.isEmpty)
        report["failures"] = .strings(failures)
        harness.write(.object(report), echo: true)
        exit(failures.isEmpty ? 0 : 1)
    }

    private static func waits(
        upTo limit: Duration, _ clock: ContinuousClock, until holds: () -> Bool
    ) async -> Duration? {
        let began = clock.now
        while !holds() {
            guard clock.now - began < limit else { return nil }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return clock.now - began
    }

    private static func seconds(_ duration: Duration?) -> JSONValue {
        duration.map { .number(Double($0.components.seconds)) } ?? .null
    }

    private static func makeRepo(in folder: String, app: AppModel, store: Store) async throws -> Repo {
        let path = URL(fileURLWithPath: folder).appendingPathComponent("atlas").path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try await Shell.check("git", ["init", "-q", "-b", "main"], cwd: path)
        try await Shell.check(
            "git", ArchivedColumnsProbe.author + ["commit", "--allow-empty", "-qm", "Draw the first map"], cwd: path
        )
        let repo = try await store.upsert(Repo(name: "Atlas", path: path))
        await app.reload()
        return repo
    }
}
#endif
