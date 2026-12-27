import Foundation
import Testing
@testable import Core

@Suite("The account an agent's card names", .tags(.subprocess), .scratchDirectory)
struct AgentCatalogHomeTests {
    private static let preview = "io.akira.unifieddev.dev.worktree-x"

    private func executable() throws -> String {
        let path = TestScratch.unique("agent-cli")
        try Data("#!/bin/sh\necho 1.0.0\n".utf8).write(to: URL(filePath: path))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return path
    }

    private func write(_ object: [String: Any], to path: String, in home: URL) throws {
        let file = home.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: object).write(to: file)
    }

    private func seededHome() throws -> URL {
        let home = URL(filePath: TestScratch.unique("seeded-home"), directoryHint: .isDirectory)
        try write(
            ["oauthAccount": ["emailAddress": "ada@example.com", "organizationType": "claude_max"]],
            to: ".claude.json", in: home
        )
        try write(
            ["claudeAiOauth": ["subscriptionType": "max", "rateLimitTier": "default_claude_max_20x"]],
            to: ".claude/.credentials.json", in: home
        )
        let claims = try JSONSerialization.data(withJSONObject: ["email": "ada@example.com"]).base64EncodedString()
        try write(["auth_mode": "chatgpt", "tokens": ["id_token": "e30.\(claims).e30"]], to: ".codex/auth.json", in: home)
        try write(["account": ["email": "ada@example.com"]], to: ".grok/auth.json", in: home)
        return home
    }

    @Test("it is the one in the home the catalogue was given", arguments: [
        (AgentKind.claudeCode, "Email"), (.codex, "Account"), (.grok, "Account"),
    ])
    func namesTheSeededAccount(_ kind: AgentKind, _ label: String) async throws {
        let catalog = AgentCatalog(overrides: [kind: try executable()], home: try seededHome())
        let status = await catalog.status(for: kind)

        #expect(status.connection == .connected)
        #expect(status.details.first { $0.label == label }?.value == "ada@example.com")
    }

    @Test("the Claude plan is read from the credential in the same home")
    func readsTheCredentialBesideIt() async throws {
        let catalog = AgentCatalog(overrides: [.claudeCode: try executable()], home: try seededHome())
        let details = await catalog.status(for: .claudeCode).details

        #expect(details.contains { $0.value == "Claude Ultra account" })
    }

    @Test("a preview with no home of its own names nobody", arguments: [AgentKind.claudeCode, .codex, .grok])
    func aPreviewWithoutAHomeNamesNobody(_ kind: AgentKind) async throws {
        let home = TranscriptHome.resolve(bundleIdentifier: Self.preview, overriddenBy: nil)
        let catalog = AgentCatalog(overrides: [kind: try executable()], home: home)
        let status = await catalog.status(for: kind)

        #expect(status.connection == .installed)
        #expect(status.details.isEmpty)
    }

    @Test("a preview takes an agent whose account it does not read as ready", arguments: [AgentKind.claudeCode, .codex, .grok])
    func aPreviewDoesNotAskToSignIn(_ kind: AgentKind) {
        let status = AgentStatus(kind: kind, connection: .installed, version: "1.0.0")

        #expect(SetupProbe.agentOutcome(status, bundleIdentifier: Self.preview) == .ready(detail: "1.0.0"))
        #expect(SetupProbe.agentOutcome(status, bundleIdentifier: Store.primaryBundleIdentifier) == .needsSignIn(detail: "1.0.0"))
    }

    @Test("a preview still says that an agent it does ask is signed out")
    func aPreviewStillAsksAntigravity() {
        let status = AgentStatus(kind: .antigravity, connection: .installed)
        #expect(SetupProbe.agentOutcome(status, bundleIdentifier: Self.preview) == .needsSignIn(detail: nil))
    }
}
