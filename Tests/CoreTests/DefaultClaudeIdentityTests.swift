import Testing
import Foundation
@testable import Core

@Suite("Default Claude identity")
struct DefaultClaudeIdentityTests {
    private final class Home {
        let url: URL

        init() throws {
            url = FileManager.default.temporaryDirectory
                .appending(path: "default-claude-identity-\(UUID().uuidString)", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }

        deinit { try? FileManager.default.removeItem(at: url) }

        func directory(_ name: String) throws -> URL {
            let directory = url.appending(path: name, directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory
        }

        func identity(_ email: String, at file: URL) throws {
            try Data(#"{"oauthAccount":{"emailAddress":"\#(email)"}}"#.utf8).write(to: file)
        }
    }

    private func defaultClaude(home: URL) throws -> AgentAccountHome {
        try #require(SpendAccounts.defaultHomes(home: home)
            .first { $0.provider == .claudeCode })
    }

    private func email(of account: AgentAccountHome) -> String? {
        AgentAccountIdentities.read([account])[account.id]?.email
    }

    @Test func theCliOwnDirectoryKeepsItsIdentityBesideItInTheHome() throws {
        let home = try Home()
        let own = try home.directory(".claude")
        try home.identity("home@identity.example", at: home.url.appending(path: ".claude.json"))
        try home.identity("stale@identity.example", at: own.appending(path: ".claude.json"))

        let account = try defaultClaude(home: home.url)

        #expect(account.identityPath == home.url.appending(path: ".claude.json"))
        #expect(email(of: account) == "home@identity.example")
    }
}
