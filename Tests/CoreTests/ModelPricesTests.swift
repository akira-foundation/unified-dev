import Testing
import Foundation
@testable import Core

@Suite("Model prices")
struct ModelPricesTests {
    @Test("the table carries the date it was measured on")
    func measuredOn() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = calendar.dateComponents([.year, .month, .day], from: ModelPrices.measuredOn)
        #expect(parts.year == 2026)
        #expect(parts.month == 12)
        #expect(parts.day == 24)
    }

    @Test("a model id matches its own row before a shorter one")
    func longestPrefixWins() {
        let five = ModelPrices.pricing(for: "claude-opus-5", provider: .claudeCode)
        let fiveFive = ModelPrices.pricing(for: "claude-opus-5-5", provider: .claudeCode)
        #expect(five?.base.input == 5)
        #expect(fiveFive?.base.input == 4)
    }

    @Test("a dated model id falls back to the family it belongs to")
    func datedIdentifier() {
        let price = ModelPrices.pricing(for: "claude-haiku-4-5-20251001", provider: .claudeCode)
        #expect(price?.base.output == 5)
    }

    @Test("the current Claude models carry their own published rates, not an older version's", arguments: [
        ("claude-opus-5-6", ModelPrice(input: 4, cacheWriteShort: 5, cacheWriteLong: 8, cacheRead: 0.20, output: 20)),
        ("claude-fable-5-2", ModelPrice(input: 8, cacheWriteShort: 10, cacheWriteLong: 16, cacheRead: 0.20, output: 40)),
        ("claude-mythos-5-2", ModelPrice(input: 8, cacheWriteShort: 10, cacheWriteLong: 16, cacheRead: 0.20, output: 40)),
        ("claude-sonnet-5-6", ModelPrice(input: 2, cacheWriteShort: 2.50, cacheWriteLong: 4, cacheRead: 0.10, output: 10)),
    ])
    func currentClaudeModels(model: String, published: ModelPrice) {
        #expect(ModelPrices.pricing(for: model, provider: .claudeCode) == ModelPricing(published))
    }

    @Test("a version the table does not know borrows no price from another version", arguments: [
        "claude-opus-5-99", "claude-fable-5-99-20270101", "claude-opus-5-5-fast", "claude-opus-50",
        "claude-opus-5-", "claude-opus-520261221",
    ])
    func unknownVersionIsUnpriced(model: String) {
        #expect(ModelPrices.pricing(for: model, provider: .claudeCode) == nil)
    }

    @Test("a release date after the id is still the same model", arguments: [
        "claude-opus-5-6-20261221", "claude-opus-5-6@20261221", "claude-opus-5-6-2026-12-21",
    ])
    func releaseDateKeepsThePrice(model: String) {
        #expect(ModelPrices.pricing(for: model, provider: .claudeCode)?.base.output == 20)
    }

    @Test("a dated id takes the longest row that is a prefix of it, not the shortest")
    func datedIdentifierPrefersTheLongerRow() {
        #expect(ModelPrices.pricing(for: "claude-opus-5-5-20260101", provider: .claudeCode)?.base.input == 4)
        #expect(ModelPrices.pricing(for: "claude-opus-5-20260101", provider: .claudeCode)?.base.input == 5)
    }

    @Test("an hour of cache costs more to write than five minutes")
    func cacheWriteWindows() throws {
        let price = try #require(ModelPrices.pricing(for: "claude-opus-5", provider: .claudeCode)).base
        let short = price.cost(of: TokenUsage(cacheWriteShort: 1_000_000))
        let long = price.cost(of: TokenUsage(cacheWriteLong: 1_000_000))
        #expect(short.cacheWrite == 6.25)
        #expect(long.cacheWrite == 10)
    }

    @Test("every column is priced on its own")
    func columns() throws {
        let spend = ModelPrices.spend(
            of: TokenUsage(
                freshInput: 1_000_000,
                cacheRead: 1_000_000,
                cacheWriteShort: 1_000_000,
                cacheWriteLong: 1_000_000,
                output: 1_000_000
            ),
            model: "claude-opus-5",
            provider: .claudeCode
        )
        #expect(spend.cost.freshInput == 5)
        #expect(spend.cost.cacheRead == 0.5)
        #expect(spend.cost.cacheWrite == 16.25)
        #expect(spend.cost.output == 25)
        #expect(spend.cost.total == 46.75)
        #expect(!spend.hasUnpricedTokens)
    }

    @Test("the cache saving is what the same tokens would have cost fresh")
    func saving() {
        let spend = ModelPrices.spend(
            of: TokenUsage(cacheRead: 2_000_000), model: "claude-opus-5", provider: .claudeCode
        )
        #expect(spend.cost.cacheRead == 1)
        #expect(spend.cost.saved == 9)
    }

    @Test("a model with no published price keeps its tokens and claims no cost")
    func unpricedModel() {
        let spend = ModelPrices.spend(
            of: TokenUsage(freshInput: 10, output: 20), model: "codex-auto-review", provider: .codex
        )
        #expect(spend.cost.total == 0)
        #expect(spend.usage.output == 20)
        #expect(spend.unpriced.output == 20)
        #expect(spend.hasUnpricedTokens)
    }

    @Test("a long Haiku prompt is priced from its own row")
    func haikuTier() throws {
        let pricing = try #require(ModelPrices.pricing(for: "claude-haiku-5-5", provider: .claudeCode))
        #expect(pricing.price(forPrompt: 100_000)?.output == 0.50)
        #expect(pricing.price(forPrompt: 100_001)?.output == 2.50)
    }

    @Test("a long Haiku prompt is charged at its own rate, through spend as well")
    func haikuTierSpend() {
        let base = ModelPrices.spend(
            of: TokenUsage(freshInput: 100_000), model: "claude-haiku-5-5", provider: .claudeCode
        )
        let long = ModelPrices.spend(
            of: TokenUsage(freshInput: 100_001), model: "claude-haiku-5-5", provider: .claudeCode
        )
        #expect(abs(base.cost.freshInput - 0.01) < 0.000_001)
        #expect(long.cost.freshInput > base.cost.freshInput * 4)
        #expect(!long.hasUnpricedTokens)
    }

    @Test("the tier is decided per request, so two short prompts are not charged as one long one")
    func tierIsPerRequest() {
        let short = TokenUsage(freshInput: 60_000)
        #expect(ModelPrices.tier(for: "claude-haiku-5-5", provider: .claudeCode, prompt: short.prompt) == .base)
        let day = short + short
        #expect(ModelPrices.tier(for: "claude-haiku-5-5", provider: .claudeCode, prompt: day.prompt) == .longPrompt)
        let priced = ModelPrices.spend(
            of: day, model: "claude-haiku-5-5", provider: .claudeCode, tier: .base
        )
        #expect(abs(priced.cost.freshInput - 0.012) < 0.000_001)
    }

    @Test("a provider that publishes no prices prices nothing")
    func providerWithoutTable() {
        #expect(ModelPrices.pricing(for: "grok-4", provider: .grok) == nil)
    }
}
