import Foundation
import Testing
@testable import Core

@Suite("When the alias probe stays out of the way", .tags(.agentProtocol), .scratchDirectory)
struct ClaudeAliasProbeRestraintTests {
    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    @Test("a managed settings source that sets anything stops the probe before any launch", arguments: [
        "root/managed-settings.json", "root/managed-settings.d/10-proxy.json",
        "preferences/tester/com.anthropic.claudecode.plist", "preferences/com.anthropic.claudecode.plist",
        "account/remote-settings.json",
    ])
    func managedSettingsStopTheProbe(document: String) async throws {
        let account = probeAccount()
        let managed = unmanaged()
        let url = document.hasPrefix("account/")
            ? account.directory.appending(path: String(document.dropFirst("account/".count)))
            : URL(filePath: TestScratch.path("managed/\(document)"))
        let contents = url.pathExtension == "plist"
            ? #"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>apiKeyHelper</key><string>x</string></dict></plist>"#
            : #"{"env":{"ANTHROPIC_BASE_URL":"https://gateway.example"}}"#
        try write(contents, to: url)
        let launches = ProbeLaunches()

        let answers = await scriptedProbe(launches, managed: managed) { alias in [probeInitLine("claude-\(alias)-5-5")] }
            .resolve(["opus"], account: account)

        #expect(launches.launches.isEmpty)
        #expect(answers.all.isEmpty)
    }

    @Test("an empty managed document, as a personal account carries, does not stop it")
    func emptyRemoteSettingsLetTheProbeRun() async throws {
        let account = probeAccount()
        try write("{}", to: account.directory.appending(path: "remote-settings.json"))
        let launches = ProbeLaunches()

        let answers = await scriptedProbe(launches) { alias in [probeInitLine("claude-\(alias)-5-5")] }
            .resolve(["opus"], account: account)

        #expect(answers.probed == ["opus": "claude-opus-5-5"])
    }

    @Test("a managed document that cannot be read is treated as one that sets something")
    func unreadableManagedSettingsStopTheProbe() async throws {
        try write("not json", to: URL(filePath: TestScratch.path("managed/root/managed-settings.json")))
        let launches = ProbeLaunches()

        _ = await scriptedProbe(launches) { _ in [] }.resolve(["opus"], account: probeAccount())

        #expect(launches.launches.isEmpty)
    }

    @Test("an alias the account pins in its settings is answered from the pin, without a launch")
    func pinnedAliasesAreReadNotProbed() async throws {
        let account = probeAccount()
        try write(
            #"{"env":{"ANTHROPIC_DEFAULT_OPUS_MODEL":"claude-opus-4-1-20250805","ANTHROPIC_BASE_URL":"https://x"}}"#,
            to: account.directory.appending(path: "settings.json")
        )
        let launches = ProbeLaunches()

        let answers = await scriptedProbe(launches) { alias in [probeInitLine("claude-\(alias)-5-5")] }
            .resolve(["opus", "sonnet"], account: account)

        #expect(answers.pinned == ["opus": "claude-opus-4-1-20250805"])
        #expect(answers.probed == ["sonnet": "claude-sonnet-5-5"])
        #expect(launches.launches.map(probedAlias(of:)) == ["sonnet"])
    }

    @Test("no launch starts while a turn of the same account is running, and another account is not held")
    func waitsForTheAccountsTurns() async {
        let activity = ClaudeAccountActivity()
        let work = probeAccount("work")
        let client = probeAccount("client")
        let lease = await activity.beginRun(work.id)
        let launches = ProbeLaunches()
        let probe = scriptedProbe(launches, activity: activity) { alias in [probeInitLine("claude-\(alias)-5-5")] }

        let held = await probe.resolve(["opus"], account: work)
        let free = await probe.resolve(["opus"], account: client)
        lease?.end()
        let afterwards = await probe.resolve(["opus"], account: work)

        #expect(held.all.isEmpty)
        #expect(free.probed == ["opus": "claude-opus-5-5"])
        #expect(afterwards.probed == ["opus": "claude-opus-5-5"])
        #expect(launches.launches.count == 2)
    }

    @Test("a turn that starts during a probe waits for the launch in flight, and the probe asks nothing more", .timeLimit(.minutes(1)))
    func aTurnWaitsForTheLaunchInFlight() async throws {
        let activity = ClaudeAccountActivity()
        let work = probeAccount()
        let launches = ProbeLaunches()
        let probe = scriptedProbe(launches, timeout: .seconds(30), activity: activity) { _ in [] }

        let answers = AwaitedAnswer<ClaudeAliasAnswers>()
        Task { answers.set(await probe.resolve(["opus", "sonnet"], account: work)) }
        await waitUntil("the probe launched") { !launches.launches.isEmpty }
        let admitted = AwaitedAnswer<ClaudeRunLease>()
        Task { if let lease = await activity.beginRun(work.id) { admitted.set(lease) } }
        await waitUntil("the turn waits for the launch") { activity.waitingRuns(work.id) == 1 }
        let admittedDuringLaunch = admitted.answer != nil
        launches.processes.first?.terminate()
        let lease = await admitted.wait(upTo: .seconds(5))
        let finished = await answers.wait(upTo: .seconds(5))
        lease?.end()

        #expect(lease != nil)
        #expect(finished != nil)
        #expect(!admittedDuringLaunch)
        #expect(launches.launches.count == 1)
    }

    @Test("the directory the CLI will use is the one checked, not one the app inherited")
    func readsTheDirectoryTheCLIWillUse() async throws {
        let userHome = URL(filePath: TestScratch.path("user"), directoryHint: .isDirectory)
        let inheritedDirectory = URL(filePath: TestScratch.path("inherited-config"), directoryHint: .isDirectory)
        try write(#"{"env":{"HTTPS_PROXY":"http://gateway.example"}}"#, to: userHome.appending(path: ".claude/remote-settings.json"))
        try FileManager.default.createDirectory(at: inheritedDirectory, withIntermediateDirectories: true)
        let launches = ProbeLaunches()
        let probe = ClaudeAliasProbe(
            executable: "claude", workRoot: probeWorkRoot(), environment: ["CLAUDE_CONFIG_DIR": inheritedDirectory.path],
            managed: unmanaged(), activity: ClaudeAccountActivity(),
            makeProcess: { launch in
                let process = ScriptedProbe(printing: [probeInitLine("claude-opus-5-5")])
                launches.record(launch, process)
                return process
            },
            userHome: userHome
        )

        let answers = await probe.resolve(["opus"], account: nil)

        #expect(launches.launches.isEmpty)
        #expect(answers.all.isEmpty)
    }

    @Test("a drop-in directory that cannot be listed is treated as one that sets something")
    func unlistableDropInsStopTheProbe() throws {
        let dropIns = URL(filePath: TestScratch.path("managed/root/managed-settings.d"), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dropIns, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dropIns.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dropIns.path) }

        #expect(unmanaged().governs(accountDirectory: probeAccount().directory))
    }

    @Test("an empty managed profile, and drop-ins that are not JSON, do not stop the probe")
    func emptyProfilesAndOtherFilesDoNotCount() throws {
        try write(
            #"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict/></plist>"#,
            to: URL(filePath: TestScratch.path("managed/preferences/com.anthropic.claudecode.plist"))
        )
        try write("anything", to: URL(filePath: TestScratch.path("managed/root/managed-settings.d/README")))

        #expect(!unmanaged().governs(accountDirectory: probeAccount().directory))
    }

    @Test("a pin that is empty or not text is no pin, and a pin is trimmed", arguments: [
        (#""   ""#, nil as String?), ("42", nil), (#"" claude-opus-4-1 ""#, "claude-opus-4-1"),
    ])
    func pinsAreReadStrictly(value: String, pinned: String?) throws {
        let settings = URL(filePath: TestScratch.path("pins/settings.json"))
        try write(#"{"env":{"ANTHROPIC_DEFAULT_OPUS_MODEL":\#(value)}}"#, to: settings)

        #expect(ClaudeAliasPins.pinned(["opus"], inSettingsAt: settings)["opus"] == pinned)
    }

    @Test("when every alias is pinned nothing is launched")
    func everyAliasPinnedLaunchesNothing() async throws {
        let account = probeAccount()
        try write(
            #"{"env":{"ANTHROPIC_DEFAULT_OPUS_MODEL":"claude-opus-4-1","ANTHROPIC_DEFAULT_SONNET_MODEL":"claude-sonnet-4-5"}}"#,
            to: account.directory.appending(path: "settings.json")
        )
        let launches = ProbeLaunches()

        let answers = await scriptedProbe(launches) { _ in [] }.resolve(["opus", "sonnet"], account: account)

        #expect(launches.launches.isEmpty)
        #expect(answers.pinned.count == 2)
    }

    @Test("every turn waiting on a probe is admitted when it ends, and the account stays held until each one leaves")
    func admitsEveryWaitingTurn() async throws {
        let activity = ClaudeAccountActivity()
        let account = AgentAccountID("work")
        #expect(activity.beginProbe(account))
        let first = AwaitedAnswer<ClaudeRunLease>()
        let second = AwaitedAnswer<ClaudeRunLease>()
        Task { if let lease = await activity.beginRun(account) { first.set(lease) } }
        Task { if let lease = await activity.beginRun(account) { second.set(lease) } }
        await waitUntil("both turns wait for the probe") { activity.waitingRuns(account) == 2 }

        activity.endProbe(account)
        let leases = [await first.wait(upTo: .seconds(5)), await second.wait(upTo: .seconds(5))].compactMap(\.self)
        leases[0].end()
        let heldByTheSecond = !activity.beginProbe(account)
        leases[1].end()
        leases[1].end()

        #expect(leases.count == 2)
        #expect(heldByTheSecond)
        #expect(activity.beginProbe(account))
    }

    @Test("a turn waiting on a probe gives its place back when its task is cancelled, and the probe is not ended")
    func aCancelledWaitLeaves() async {
        let activity = ClaudeAccountActivity()
        let account = AgentAccountID("work")
        #expect(activity.beginProbe(account))
        let answered = AwaitedAnswer<Bool>()
        let waiting = Task {
            let lease = await activity.beginRun(account)
            answered.set(lease != nil)
        }
        await waitUntil("the turn waits for the probe") { activity.waitingRuns(account) == 1 }

        waiting.cancel()
        let admitted = await answered.wait(upTo: .seconds(5))
        let heldAfterwards = activity.isRunning(account)
        let probeStillHeld = !activity.beginProbe(account)
        activity.endProbe(account)

        #expect(admitted == false)
        #expect(!heldAfterwards)
        #expect(probeStillHeld)
    }

    @Test("a ticket withdrawn before it is presented is never admitted, and one withdrawn after admission keeps its lease")
    func aWithdrawnTicketIsRefused() async {
        let activity = ClaudeAccountActivity()
        let account = AgentAccountID("work")
        let early = ClaudeRunTicket()
        activity.withdraw(early)
        let late = ClaudeRunTicket()

        let refused = await activity.beginRun(account, ticket: early)
        let lease = await activity.beginRun(account, ticket: late)
        activity.withdraw(late)
        let heldAfterLateWithdrawal = activity.isRunning(account)
        lease?.end()

        #expect(refused == nil)
        #expect(lease != nil)
        #expect(heldAfterLateWithdrawal)
        #expect(!activity.isRunning(account))
    }

    @Test("a lease dropped without being ended still frees its account")
    func aDroppedLeaseFreesTheAccount() async {
        let activity = ClaudeAccountActivity()
        let account = AgentAccountID("work")
        do {
            _ = await activity.beginRun(account)
        }

        #expect(!activity.isRunning(account))
    }
}
