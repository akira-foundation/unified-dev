import Testing
import Foundation
@testable import Core

@Suite("Names the copied sign-in command clears")
struct AgentAccountSignInNameTests {
    @Test(
        "the copied sign-in command clears the same unusual names the app's own launch clears",
        .tags(.subprocess, .security),
        arguments: SignInShell.passingUnusualNames
    )
    func theCopiedSignInCommandClearsWhatTheLaunchClears(shell: String) async throws {
        let root = URL(filePath: TestScratch.unique("sign-in-names"), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let fake = root.appending(path: "claude")
        try Data("#!/bin/sh\nexec /usr/bin/env\n".utf8).write(to: fake)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)
        var dirty = SignInShell.dirty
        for name in SignInShell.unusualNames { dirty[name] = "inherited" }
        let launched = AgentAccountEnvironment.apply(launching: .claudeCode, as: nil, to: dirty)
        let command = AgentAccountCreation.signInCommand(
            executable: fake.path, provider: .claudeCode, account: nil, directory: root.path
        )

        let result = try await Shell.run(shell, ["-c", command], env: dirty)

        #expect(result.ok, "\(shell) exited \(result.status): \(result.stderr)")
        for name in SignInShell.unusualNames {
            #expect(
                result.stdout.contains("\(name)=inherited") == (launched[name] != nil),
                "\(String(reflecting: name)) is treated differently by \(shell) and by the launch"
            )
        }
    }

    @Test(
        """
        a name holding a byte outside printable ASCII stops the copied command before anything runs, \
        because a multibyte locale could join that byte to the quote that closes the name
        """,
        .tags(.subprocess, .security),
        arguments: SignInShell.passingUnusualNames
    )
    func aNameOutsidePrintableASCIIStopsTheCommand(shell: String) async throws {
        let root = URL(filePath: TestScratch.unique("sign-in-bytes"), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let fake = root.appending(path: "claude")
        try Data("#!/bin/sh\nexec /usr/bin/env\n".utf8).write(to: fake)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake.path)
        let marker = root.appending(path: "ran")
        var dirty = SignInShell.dirty
        dirty["LC_ALL"] = "zh_CN.eucCN"
        dirty["CLAUDE_\u{E9}"] = "x"
        dirty["CLAUDE_$(/usr/bin/touch \(marker.path))'"] = "x"
        let command = AgentAccountCreation.signInCommand(
            executable: fake.path, provider: .claudeCode, account: nil, directory: root.path
        )

        let result = try await Shell.run(shell, ["-c", command], env: dirty)

        #expect(!result.ok, "\(shell) carried on with a name it cannot quote safely")
        #expect(result.stderr.contains(AgentAccountEnvironment.listingFailure))
        #expect(!result.stdout.contains("CLAUDECODE="), "\(shell) launched the agent anyway")
        #expect(!FileManager.default.fileExists(atPath: marker.path), "\(shell) ran the name it was given")
    }
}
