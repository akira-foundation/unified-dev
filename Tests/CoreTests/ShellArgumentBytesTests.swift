import Foundation
import Testing
@testable import Core

@Suite("Shell argument bytes", .tags(.subprocess))
struct ShellArgumentBytesTests {
    static let composed = "tarefa-p\u{f4}r-painel"
    static let decomposed = "tarefa-po\u{302}r-painel"

    static func received(_ result: ShellResult) -> [UInt8] {
        Array(result.stdout.utf8)
    }

    @Test("An argument reaches the child byte for byte", arguments: [composed, decomposed])
    func argument(_ branch: String) async throws {
        let result = try await Shell.run("/bin/sh", ["-c", "printf %s \"$1\"", "sh", branch])
        #expect(result.ok)
        #expect(Self.received(result) == Array(branch.utf8))
    }

    @Test("An environment value reaches the child byte for byte", arguments: [composed, decomposed])
    func environment(_ branch: String) async throws {
        let result = try await Shell.run("/bin/sh", ["-c", "printf %s \"$UD_BRANCH\""], env: ["UD_BRANCH": branch])
        #expect(result.ok)
        #expect(Self.received(result) == Array(branch.utf8))
    }

    @Test("The Bitbucket branch query reaches bkt in the form git stores the branch")
    func bitbucketQuery() async throws {
        let repository = ForgeRepository(
            kind: .bitbucket, host: "bitbucket.org", owner: "example-workspace", name: "example-repo"
        )
        let arguments = Bitbucket.pullRequestQueryArguments(
            branch: Self.composed, in: repository, context: "unifieddev"
        )
        let result = try await Shell.run("/bin/sh", ["-c", "printf '%s\\n' \"$@\"", "sh"] + arguments)
        #expect(result.stdout.utf8.split(separator: UInt8(ascii: "\n")).map(Array.init).contains(
            Array("q=source.branch.name=\"\(Self.composed)\"".utf8)
        ))
    }

    @Test("A child keeps a process group of its own")
    func processGroup() async throws {
        let result = try await Shell.run("/bin/sh", ["-c", "ps -o pgid= -p $$ | tr -d ' '; echo $$"])
        #expect(result.lines.count == 2 && result.lines.first == result.lines.last)
    }

    @Test("A child starts in the directory it was given and reports its own exit status")
    func directoryAndStatus() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ud-\(UUID().uuidString)-p\u{f4}r")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try await Shell.run("/bin/sh", ["-c", "basename \"$PWD\"; exit 7"], cwd: directory.path)
        #expect(result.status == 7)
        #expect(
            result.trimmed.precomposedStringWithCanonicalMapping
                == directory.lastPathComponent.precomposedStringWithCanonicalMapping
        )
    }

    @Test("A child killed by a signal is not reported as a success")
    func killedBySignal() async throws {
        let result = try await Shell.run("/bin/sh", ["-c", "kill -9 $$"])
        #expect(!result.ok)
    }
}
