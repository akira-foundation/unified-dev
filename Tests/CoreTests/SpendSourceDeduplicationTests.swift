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

    private func addRow(
        _ id: String,
        _ provider: AgentKind,
        at directory: URL,
        to store: Store,
        createdAt: Date = Date()
    ) async throws {
        try await store.add(AgentAccountRow(
            id: AgentAccountID(id), provider: provider, directory: directory.path, createdAt: createdAt
        ))
    }

    private func turn(_ key: String, in file: String) -> SpendTurn {
        SpendTurn(
            file: file,
            key: key,
            provider: .codex,
            day: Date(timeIntervalSince1970: 1_791_676_800),
            model: "gpt-6-sol",
            directory: "/Users/ada/api",
            tier: .base,
            usage: TokenUsage(output: 5)
        )
    }

    private func cursor(_ file: String) -> TranscriptCursor {
        TranscriptCursor(
            path: file, provider: .codex, size: 100, modifiedAt: Date(timeIntervalSince1970: 1_791_676_800), offset: 10
        )
    }

    private func laterCount(_ output: Int) -> String {
        codexCount(output).replacingOccurrences(of: #""ordinal":2"#, with: #""ordinal":3"#)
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

    @Test func removingAnAliasReadsTheUnreadTailThroughTheAccountThatStays() async throws {
        let home = try SpendHome()
        try writeBoth(home)
        let linkedCodex = try link("linked-codex", to: home.root.appending(path: ".codex"), in: home)
        let store = try makeTestStore("source-dedup")
        try await addRow("codex.linked", .codex, at: linkedCodex, to: store)
        let indexer = SpendIndexer(store: store, home: home.root)
        _ = try await indexer.refresh()
        try home.write([codexContext("gpt-6-sol", directory: "/Users/ada/api"), codexCount(7), laterCount(3)]
            .joined(separator: "\n") + "\n", to: home.codex)

        let unread = try await indexer.read(account: account("codex.linked", .codex, at: linkedCodex))

        #expect(unread.isEmpty)
        #expect(try await output(of: .codex, in: store) == 10)
    }

    @Test func forgettingUnderAnAliasKeepsResponseKeysAndSiblingDirectories() async throws {
        let store = try makeTestStore("source-dedup")
        let alias = "/t/alias/s.jsonl"
        let sibling = "/t/aliasing/s.jsonl"
        try await store.record([turn(alias + "#o1", in: alias), turn("msg_9", in: alias)], reaching: cursor(alias))
        try await store.record([turn(sibling + "#o1", in: sibling)], reaching: cursor(sibling))

        try await store.forgetPathScopedSpend(under: "/t/alias")

        #expect(try await output(of: .codex, in: store) == 10)
        #expect(try await store.transcriptCursors(forPaths: [alias, sibling]).keys.sorted() == [sibling])
    }

    @Test func removingTheAccountThatWasReadLetsItsAliasCountTheSpendOnce() async throws {
        let home = try SpendHome()
        let shared = home.root.appending(path: "shared-codex")
        let file = shared.appending(path: "sessions/2026/10/11/\(home.codex.lastPathComponent)")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try home.write([codexContext("gpt-6-sol", directory: "/Users/ada/api"), codexCount(7)]
            .joined(separator: "\n") + "\n", to: file)
        let first = account("codex.first", .codex, at: try link("first", to: shared, in: home))
        let second = account("codex.second", .codex, at: try link("second", to: shared, in: home))
        let store = try makeTestStore("source-dedup")
        try await addRow("codex.first", .codex, at: first.directory, to: store, createdAt: Date(timeIntervalSince1970: 1))
        try await addRow("codex.second", .codex, at: second.directory, to: store, createdAt: Date(timeIntervalSince1970: 2))
        let indexer = SpendIndexer(store: store, home: home.root)
        _ = try await indexer.refresh()
        #expect(try await output(of: .codex, in: store) == 7)

        try home.write([codexContext("gpt-6-sol", directory: "/Users/ada/api"), codexCount(7), laterCount(3)]
            .joined(separator: "\n") + "\n", to: file)

        let unread = try await indexer.read(account: first)
        try await store.forgetAgentAccount(first.id)
        try FileManager.default.removeItem(at: shared)
        _ = try await indexer.refresh()

        #expect(unread.isEmpty)
        #expect(try await output(of: .codex, in: store) == 10)
    }
}
