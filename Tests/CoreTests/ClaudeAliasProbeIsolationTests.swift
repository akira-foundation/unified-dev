import Foundation
import Testing
@testable import Core

@Suite("What the alias probe lets out of this Mac, and what it leaves behind", .tags(.agentProtocol, .subprocess), .scratchDirectory, .timeLimit(.minutes(10)))
struct ClaudeAliasProbeIsolationTests {
    private func fakeCLI(_ body: String) throws -> String {
        let path = TestScratch.path("bin/claude-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true
        )
        try ("#!/bin/sh\n" + body + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return path
    }

    private func realProbe(_ executable: String, inherited: [String: String] = [:]) -> ClaudeAliasProbe {
        ClaudeAliasProbe(
            executable: executable, workRoot: probeWorkRoot(),
            environment: ["PATH": "/usr/bin:/bin"].merging(inherited) { _, new in new },
            sleep: deadlineNeverReached, exitGrace: .milliseconds(500), managed: unmanaged(),
            activity: ClaudeAccountActivity()
        )
    }

    @Test("a CLI that ignores the request to stop is killed, and the probe still answers")
    func killsACLIThatIgnoresTerminate() async {
        let launches = ProbeLaunches()
        let probe = scriptedProbe(launches, sleep: deadlineNeverReached, ignoresTerminate: true) { alias in [probeInitLine("claude-\(alias)-5-5")] }

        let answers = await probe.resolve(["opus", "sonnet"], account: probeAccount())

        #expect(answers.probed == ["opus": "claude-opus-5-5", "sonnet": "claude-sonnet-5-5"])
        #expect(launches.processes.map(\.killCount) == [1, 1])
        #expect(launches.processes.allSatisfy { !$0.isRunning })
    }

    @Test("a process that ignores SIGTERM is ended by SIGKILL instead of holding the probe")
    func endsARealProcessThatIgnoresSigterm() async throws {
        let record = TestScratch.path("record")
        try FileManager.default.createDirectory(atPath: record, withIntermediateDirectories: true)
        let cli = try fakeCLI("""
        trap '' TERM
        echo $$ > "$PROBE_RECORD/pid"
        echo '{"type":"system","subtype":"init","model":"claude-opus-5-5"}'
        exec /bin/sleep 600
        """)

        let answers = await realProbe(cli, inherited: ["PROBE_RECORD": record]).resolve(["opus"], account: probeAccount())
        let pid = try #require(Int32(String(contentsOfFile: record + "/pid", encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)))

        await waitUntil("the killed process is gone", within: .seconds(30)) { kill(pid, 0) != 0 }
        if kill(pid, 0) == 0 { kill(pid, SIGKILL) }

        #expect(answers.probed == ["opus": "claude-opus-5-5"])
    }

    @Test("the address the CLI is given gets no answer and every proxy it is given refuses, while the CLI runs")
    func nothingTheCLISendsGetsAnAnswer() async throws {
        let record = TestScratch.path("record")
        try FileManager.default.createDirectory(atPath: record, withIntermediateDirectories: true)
        let cli = try fakeCLI("""
        printf '%s\\0' "$@" > "$PROBE_RECORD/args"
        env > "$PROBE_RECORD/env.partial" && mv "$PROBE_RECORD/env.partial" "$PROBE_RECORD/env"
        while [ ! -e "$PROBE_RECORD/go" ]; do /bin/sleep 0.05; done
        echo '{"type":"system","subtype":"init","model":"claude-opus-5-5"}'
        exec /bin/sleep 30
        """)
        let inherited = [
            "PROBE_RECORD": record,
            "ANTHROPIC_BASE_URL": "https://api.anthropic.com",
            "HTTPS_PROXY": "http://proxy.example:8080",
        ]

        let answers = AwaitedAnswer<ClaudeAliasAnswers>()
        let probe = realProbe(cli, inherited: inherited)
        let account = probeAccount()
        let run = Task { answers.set(await probe.resolve(["opus"], account: account)) }
        defer { run.cancel() }
        while !FileManager.default.fileExists(atPath: record + "/env"), answers.answer == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let environment = try String(contentsOfFile: record + "/env", encoding: .utf8)
            .split(separator: "\n")
            .reduce(into: [String: String]()) { found, line in
                guard let equals = line.firstIndex(of: "=") else { return }
                found[String(line[..<equals])] = String(line[line.index(after: equals)...])
            }
        let arguments = try String(contentsOfFile: record + "/args", encoding: .utf8).split(separator: "\0").map(String.init)
        let settingsAt = try #require(arguments.firstIndex(of: "--settings"))
        let settings = try JSONDecoder().decode(SettingsEnvironment.self, from: Data(arguments[settingsAt + 1].utf8)).env
        let named = ["ANTHROPIC_BASE_URL"] + Self.proxyNames
        let base = try #require(environment["ANTHROPIC_BASE_URL"].flatMap(LoopbackExchange.port(of:)))
        let proxies = Self.proxyNames.map { environment[$0].flatMap(LoopbackExchange.port(of:)) }
        let modelRequest = LoopbackExchange.send(
            "POST /v1/messages HTTP/1.1\r\nHost: api.anthropic.com\r\n\r\n", to: base, waiting: .seconds(2)
        )
        let proxied = await LoopbackExchange.sendAtOnce(
            "CONNECT api.anthropic.com:443 HTTP/1.1\r\n\r\n", to: proxies.compactMap(\.self), waiting: .seconds(15)
        )
        try "".write(toFile: record + "/go", atomically: true, encoding: .utf8)
        await withTaskCancellationHandler { await run.value } onCancel: { run.cancel() }
        let resolved = answers.answer

        #expect(resolved?.probed == ["opus": "claude-opus-5-5"])
        #expect(modelRequest?.isStillWaiting == true, "\(String(describing: modelRequest))")
        #expect(proxies.allSatisfy { $0 != nil && $0 != base })
        #expect(proxied.count == Self.proxyNames.count)
        #expect(proxied.allSatisfy { $0?.wasClosedUnanswered == true }, "\(proxied)")
        #expect(named.allSatisfy { settings[$0] != nil && settings[$0] == environment[$0] })
    }

    private static let proxyNames = ["ALL_PROXY", "HTTPS_PROXY", "HTTP_PROXY", "all_proxy", "http_proxy", "https_proxy"]

    private struct SettingsEnvironment: Decodable {
        let env: [String: String]
    }

    @Test("each probe runs in a directory of its own, found empty and removed afterwards")
    func runsInAFreshDirectory() async throws {
        let record = TestScratch.path("record")
        try FileManager.default.createDirectory(atPath: record, withIntermediateDirectories: true)
        let cli = try fakeCLI("""
        pwd -P >> "$PROBE_RECORD/cwd"
        ls -A | wc -l | tr -d ' ' >> "$PROBE_RECORD/entries"
        touch left-behind
        echo '{"type":"system","subtype":"init","model":"claude-opus-5-5"}'
        """)
        let probe = realProbe(cli, inherited: ["PROBE_RECORD": record])

        _ = await probe.resolve(["opus"], account: probeAccount())
        _ = await probe.resolve(["opus"], account: probeAccount())
        let directories = try String(contentsOfFile: record + "/cwd", encoding: .utf8).split(separator: "\n").map(String.init)
        let entries = try String(contentsOfFile: record + "/entries", encoding: .utf8).split(separator: "\n")

        #expect(directories.count == 2)
        #expect(Set(directories).count == 2)
        #expect(entries == ["0", "0"])
        #expect(!directories.contains { $0.contains(AgentScratchDirectory.folderName) })
        #expect(directories.allSatisfy { !FileManager.default.fileExists(atPath: $0) })
    }
}
