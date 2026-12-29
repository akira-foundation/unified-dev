import CryptoKit
import Foundation
import Synchronization
import Testing
@testable import Core

enum InventedLogin: String, CaseIterable, Sendable {
    case unexpired, expired

    var credentials: String {
        let expiry = Date.now.addingTimeInterval(self == .expired ? -3600 : 86400)
        return #"{"claudeAiOauth":{"accessToken":"invented-access","refreshToken":"invented-refresh","#
            + #""expiresAt":\#(Int(expiry.timeIntervalSince1970 * 1000)),"scopes":["user:inference","user:profile"],"#
            + #""subscriptionType":"max"}}"#
    }
}

enum ProbePace: Sendable {
    case asTheAppRuns, untilRequestsAreSent
}

struct ConfinedRun: Sendable {
    let process: HeldProcess
    let model: RecordingRelay
    let proxy: RecordingRelay
}

final class ConfinedClaude: Sendable {
    let account: AgentAccountHome
    let credentials: Data
    private let executable: String
    private let root: String
    private let login: InventedLogin
    private let pace: ProbePace
    private let sandbox: LocalOnlySandbox
    private let withholdsProxy: Bool
    private let started = Mutex<[ConfinedRun]>([])

    init(login: InventedLogin, pace: ProbePace = .untilRequestsAreSent, withholdsProxy: Bool = false) async throws {
        await LoginShellPath.ready()
        self.login = login
        self.pace = pace
        credentials = Data(login.credentials.utf8)
        self.withholdsProxy = withholdsProxy
        executable = try LocalOnlySandbox.canonical(#require(Shell.which("claude")))
        let scratch = TestScratch.unique("confined")
        for name in ["home", "account", "work", "tmp", "bin"] {
            try FileManager.default.createDirectory(atPath: scratch + "/" + name, withIntermediateDirectories: true)
        }
        root = try LocalOnlySandbox.canonical(scratch)
        sandbox = try LocalOnlySandbox(writable: root, readable: (executable as NSString).deletingLastPathComponent)
        account = AgentAccountHome(
            provider: .claudeCode, id: AgentAccountID("invented"),
            directory: URL(filePath: root + "/account", directoryHint: .isDirectory), isDefault: false
        )
        try credentials.write(to: account.directory.appending(path: ".credentials.json"))
        let keychain = root + "/bin/security"
        try "#!/bin/sh\necho \"$@\" >> '\(root)/tmp/keychain'\nexit 44\n".write(toFile: keychain, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: keychain)
    }

    var runs: [ConfinedRun] { started.withLock { $0 } }

    var keychainRequests: [String] {
        let log = (try? String(contentsOfFile: root + "/tmp/keychain", encoding: .utf8)) ?? ""
        return log.split(separator: "\n").map(String.init)
    }

    var keychainEntries: Set<String> {
        let digest = SHA256.hash(data: Data(account.directory.path.utf8)).map { String(format: "%02x", $0) }.joined().prefix(8)
        return ["Claude Code-\(digest)", "Claude Code-credentials-\(digest)"]
    }

    func probe() -> ClaudeAliasProbe {
        ClaudeAliasProbe(
            executable: executable, workRoot: root + "/work",
            environment: ["PATH": root + "/bin:/usr/bin:/bin", "HOME": root + "/home", "TMPDIR": root + "/tmp"],
            timeout: pace == .asTheAppRuns ? ClaudeAliasProbe.timeout : .seconds(60),
            exitGrace: pace == .asTheAppRuns ? ClaudeAliasProbe.exitGrace : .seconds(10), managed: unmanaged(), activity: ClaudeAccountActivity(),
            makeProcess: { self.start($0) }, userHome: URL(filePath: root + "/home", directoryHint: .isDirectory)
        )
    }

    func accountFiles() throws -> [String: Data] {
        let directory = account.directory.path
        return try FileManager.default.subpathsOfDirectory(atPath: directory).reduce(into: [:]) { files, name in
            let path = directory + "/" + name
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            files[name] = isDirectory.boolValue ? Data() : try Data(contentsOf: URL(filePath: path))
        }
    }

    private func start(_ launch: AgentLaunch) -> any AgentProcessing {
        guard let base = launch.environment["ANTHROPIC_BASE_URL"].flatMap(LoopbackExchange.port(of:)),
              let refusing = launch.environment["HTTPS_PROXY"].flatMap(LoopbackExchange.port(of:)),
              let model = RecordingRelay(to: base), let proxy = RecordingRelay(to: refusing) else {
            Issue.record("the probe launched the CLI without its two local addresses")
            return ScriptedProbe(printing: [])
        }
        let renews = login == .expired
        let holds = pace == .untilRequestsAreSent
        let relayed = redirected(launch, [base: model.port, refusing: proxy.port])
        let confined = sandbox.confining(relayed, reaching: [model.port, proxy.port])
        let process = HeldProcess(
            AgentLaunch.spawn(confined),
            answersOnce: {
                !holds || (model.saw("POST /v1/messages") && (!renews || proxy.saw("CONNECT platform.claude.com:443")))
            },
            exitsOnce: { model.isSettled && proxy.isSettled }
        )
        started.withLock { $0.append(ConfinedRun(process: process, model: model, proxy: proxy)) }
        return process
    }

    private func redirected(_ launch: AgentLaunch, _ ports: [UInt16: UInt16]) -> AgentLaunch {
        let redirect: (String) -> String = { text in
            ports.reduce(text) { $0.replacingOccurrences(of: "127.0.0.1:\($1.key)", with: "127.0.0.1:\($1.value)") }
        }
        var arguments = launch.arguments.map(redirect)
        var environment = launch.environment.mapValues(redirect)
        if withholdsProxy {
            for variable in ClaudeAliasProbe.proxyVariables {
                environment[variable] = nil
                arguments = arguments.map { $0.replacingOccurrences(of: "\"\(variable)\"", with: "\"UNUSED_\(variable)\"") }
            }
        }
        return AgentLaunch(executable: launch.executable, arguments: arguments, cwd: launch.cwd, environment: environment)
    }
}
