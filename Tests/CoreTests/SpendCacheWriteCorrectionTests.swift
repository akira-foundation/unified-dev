import Testing
import Foundation
@testable import Core

@Suite("Correcting indexed Codex cache writes", .tags(.persistence), .scratchDirectory)
struct SpendCacheWriteCorrectionTests {
    private static let tableBeforeTheFix = "1797897600"

    private func gone(_ provider: AgentKind) -> TranscriptCursor {
        TranscriptCursor(path: "/gone/a.jsonl", provider: provider, size: 1, modifiedAt: Date(), offset: 1)
    }

    private func store(pricedOn stamp: String?, holding turns: [SpendTurn]) async throws -> Store {
        let store = try makeTestStore("cache-writes")
        try await store.setSetting(SpendRetention.pricedOnKey, stamp)
        try await store.record(turns, reaching: gone(.codex))
        return store
    }

    private func usage(in store: Store) async throws -> [TokenUsage] {
        try await store.spendDays(since: Date(timeIntervalSince1970: 0)).map(\.usage)
    }

    @Test("turns of an older build lose the writes from their input once, with the transcript gone", arguments: [
        nil, "0", tableBeforeTheFix,
    ])
    func correctsOnce(stamp: String?) async throws {
        let store = try await store(pricedOn: stamp, holding: [indexedTurn(
            "a", model: "gpt-5.6-sol",
            usage: TokenUsage(freshInput: 200_000, cacheRead: 40_000, cacheWriteShort: 100_000, output: 10),
            tier: .unpriced, provider: .codex
        )])
        let indexer = SpendIndexer(store: store, home: try SpendHome().root)

        let first = try await indexer.refresh()
        let second = try await indexer.refresh()

        #expect(first.repriced)
        #expect(!second.repriced)
        let days = try await store.spendDays(since: Date(timeIntervalSince1970: 0))
        #expect(days.map(\.usage) == [
            TokenUsage(freshInput: 100_000, cacheRead: 40_000, cacheWriteShort: 100_000, output: 10),
        ])
        #expect(days.map(\.tier) == [.base])
        #expect(days.first?.spend.cost.cacheWrite == 0.625)
    }

    @Test("turns indexed under a table that already kept writes apart are not corrected again")
    func laterTableLeavesTheInput() async throws {
        let written = TokenUsage(freshInput: 100, cacheWriteShort: 40)
        let store = try await store(
            pricedOn: SpendRetention.stamp(of: ModelPrices.measuredOn),
            holding: [indexedTurn("a", model: "gpt-5.6-sol", usage: written, tier: .base, provider: .codex)]
        )

        let repriced = try await store.repriceSpendTurns(pricedOn: ModelPrices.measuredOn.addingTimeInterval(86_400))

        #expect(repriced)
        #expect(try await usage(in: store) == [written])
    }

    @Test("Claude turns keep their input, which never held the writes")
    func claudeIsLeftAlone() async throws {
        let written = TokenUsage(freshInput: 100, cacheWriteShort: 40)
        let store = try await store(
            pricedOn: "0", holding: [indexedTurn("a", model: "claude-opus-5-6", usage: written, tier: .base)]
        )

        _ = try await store.repriceSpendTurns(pricedOn: ModelPrices.measuredOn)

        #expect(try await usage(in: store) == [written])
    }

    @Test("a turn with more writes than input is held at zero")
    func neverBelowZero() async throws {
        let store = try await store(pricedOn: "0", holding: [indexedTurn(
            "a", model: "gpt-5.6-sol", usage: TokenUsage(freshInput: 30, cacheWriteShort: 40),
            tier: .base, provider: .codex
        )])

        _ = try await store.repriceSpendTurns(pricedOn: ModelPrices.measuredOn)

        #expect(try await usage(in: store) == [TokenUsage(cacheWriteShort: 30)])
    }

    @Test("reading one account first corrects the old turns, and the refresh after it leaves the new ones")
    func readingAnAccountCorrectsFirst() async throws {
        let home = try SpendHome()
        try home.write([codexContext("gpt-5.6-sol", directory: "/Users/ada/api"), codexCount(7, written: 5)]
            .joined(separator: "\n") + "\n", to: home.codex)
        let store = try await store(pricedOn: "0", holding: [indexedTurn(
            "old", model: "gpt-5.6-sol", usage: TokenUsage(freshInput: 100, cacheWriteShort: 40),
            tier: .base, provider: .codex
        )])
        let indexer = SpendIndexer(store: store, home: home.root)
        let account = try #require(SpendAccounts.defaultHomes(home: home.root).first { $0.provider == .codex })

        _ = try await indexer.read(account: account)
        _ = try await indexer.refresh()

        let total = try await spendTotals(in: store)
        #expect(total == TokenUsage(freshInput: 60 + 1, cacheRead: 4, cacheWriteShort: 40 + 5, output: 7))
    }
}
