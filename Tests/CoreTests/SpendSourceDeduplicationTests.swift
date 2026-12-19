import Testing
import Foundation
@testable import Core

@Suite("Spend source deduplication", .tags(.persistence))
struct SpendSourceDeduplicationTests {
    private func account(_ id: String, _ provider: AgentKind, at directory: URL) -> AgentAccountHome {
        AgentAccountHome(provider: provider, id: AgentAccountID(id), directory: directory, isDefault: false)
    }

    private func link(_ name: String, to target: URL, in home: SpendHome) throws -> URL {
        let link = home.root.appending(path: name)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        return link
    }

    private func writeBoth(_ home: SpendHome) throws {
        try home.write([claudeLine(10), idlessLine(5)].joined(separator: "\n") + "\n", to: home.claude)
        try home.write([codexContext("gpt-6-sol", directory: "/Users/ada/api"), codexCount(7)]
            .joined(separator: "\n") + "\n", to: home.codex)
    }

    private func addRow(_ id: String, _ provider: AgentKind, at directory: URL, to store: Store) async throws {
        try await store.add(AgentAccountRow(id: AgentAccountID(id), provider: provider, directory: directory.path))
    }

    private func output(of provider: AgentKind, in store: Store) async throws -> Int {
        let days = try await store.spendDays(since: Date(timeIntervalSince1970: 0))
        return TokenUsage.sum(days.filter { $0.provider == provider }.map(\.usage)).output
    }

    @Test func anAccountThatIsASymlinkToTheDefaultHomeIsReadOnce() throws {
        let home = try SpendHome()
        let defaults = SpendAccounts.defaultHomes(home: home.root)
        let linked = try link("linked-claude", to: home.root.appending(path: ".claude"), in: home)
        let accounts = defaults + [account("linked", .claudeCode, at: linked)]

        let sources = TranscriptSources.sources(accounts: accounts)

        #expect(sources.filter { $0.provider == .claudeCode }.map(\.home) == [home.root.appending(path: ".claude")])
        #expect(TranscriptSources.aliases(accounts: accounts).map(\.home) == [linked])
    }

    @Test(.enabled(if: NSTemporaryDirectory().hasPrefix("/var/")))
    func thePrivateVarSpellingOfAHomeIsTheSameHome() throws {
        let home = try SpendHome()
        let plain = home.root.appending(path: ".codex")
        let spelled = URL(filePath: "/private" + plain.path, directoryHint: .isDirectory)
        let accounts = [account("plain", .codex, at: plain), account("spelled", .codex, at: spelled)]

        #expect(TranscriptSources.sources(accounts: accounts).map(\.home) == [plain])
        #expect(TranscriptSources.aliases(accounts: accounts).map(\.home) == [spelled])
    }

    @Test func theSameDirectoryNamedTwiceIsNotAnAlias() throws {
        let home = try SpendHome()
        let codex = home.root.appending(path: ".codex")
        let twice = [account("one", .codex, at: codex), account("two", .codex, at: codex)]

        #expect(TranscriptSources.sources(accounts: twice).count == 1)
        #expect(TranscriptSources.aliases(accounts: twice).isEmpty)
    }

    @Test func aLinkedAccountIsIndexedOnceAndItsSpendCountedOnce() async throws {
        let home = try SpendHome()
        try writeBoth(home)
        let store = try makeTestStore("source-dedup")
        let linkedCodex = try link("linked-codex", to: home.root.appending(path: ".codex"), in: home)
        let linkedClaude = try link("linked-claude", to: home.root.appending(path: ".claude"), in: home)
        try await addRow("codex.linked", .codex, at: linkedCodex, to: store)
        try await addRow("claude.linked", .claudeCode, at: linkedClaude, to: store)

        let outcome = try await SpendIndexer(store: store, home: home.root).refresh()

        #expect(outcome.filesRead == 2)
        let census = try #require(try await spendCensus(in: store))
        #expect(census[.codex]?.files == 1)
        #expect(census[.claudeCode]?.files == 1)
        #expect(try await output(of: .codex, in: store) == 7)
        #expect(try await output(of: .claudeCode, in: store) == 15)
    }

    @Test func spendAlreadyCountedThroughALinkIsForgottenAndCountedOnce() async throws {
        let home = try SpendHome()
        try writeBoth(home)
        let linkedCodex = try link("linked-codex", to: home.root.appending(path: ".codex"), in: home)
        let linkedClaude = try link("linked-claude", to: home.root.appending(path: ".claude"), in: home)
        let store = try makeTestStore("source-dedup")
        let unaware = SpendIndexer(store: store, home: TranscriptHome.nowhere)
        _ = try await unaware.read(account: account("claude.linked", .claudeCode, at: linkedClaude))
        _ = try await unaware.read(account: account("codex.linked", .codex, at: linkedCodex))
        #expect(try await output(of: .codex, in: store) == 7)
        try await addRow("codex.linked", .codex, at: linkedCodex, to: store)
        try await addRow("claude.linked", .claudeCode, at: linkedClaude, to: store)

        _ = try await SpendIndexer(store: store, home: home.root).refresh()

        #expect(try await output(of: .codex, in: store) == 7)
        #expect(try await output(of: .claudeCode, in: store) == 15)
        let aliasPaths = [
            linkedCodex.appending(path: "sessions/2026/10/11/\(home.codex.lastPathComponent)").path,
            linkedClaude.appending(path: "projects/-Users-ada-work/session.jsonl").path,
        ]
        #expect(try await store.transcriptCursors(forPaths: aliasPaths).isEmpty)
    }

    @Test func removingAnAccountThatAnotherAccountAlsoReadsDoesNotReadItAgain() async throws {
        let home = try SpendHome()
        try writeBoth(home)
        let linkedCodex = try link("linked-codex", to: home.root.appending(path: ".codex"), in: home)
        let store = try makeTestStore("source-dedup")
        let indexer = SpendIndexer(store: store, home: home.root)
        _ = try await indexer.refresh()

        let unread = try await indexer.read(account: account("codex.linked", .codex, at: linkedCodex))

        #expect(unread.isEmpty)
        #expect(try await output(of: .codex, in: store) == 7)
    }
}
