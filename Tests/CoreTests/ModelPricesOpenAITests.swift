import Testing
import Foundation
@testable import Core

private struct PublishedRates: Sendable {
    let model: String
    let short: [Double]
    let long: [Double]
}

private func rates(_ price: ModelPrice?) -> [Double]? {
    price.map { [$0.input, $0.cacheRead, $0.cacheWriteShort, $0.cacheWriteLong, $0.output] }
}

@Suite("OpenAI model prices")
struct ModelPricesOpenAITests {
    private static let published = [
        PublishedRates(model: "gpt-6.3-astra", short: [8, 0.40, 10, 20, 40], long: [16, 0.80, 20, 40, 60]),
        PublishedRates(model: "gpt-6.2-astra", short: [8, 0.40, 10, 20, 40], long: [16, 0.80, 20, 40, 60]),
        PublishedRates(model: "gpt-6.2-sol", short: [2, 0.10, 2.50, 5, 10], long: [4, 0.20, 5, 10, 15]),
        PublishedRates(model: "gpt-6.1-terra", short: [1, 0.05, 1.25, 2.50, 5], long: [2, 0.10, 2.50, 5, 7.50]),
        PublishedRates(model: "gpt-6-astra", short: [10, 1, 12.50, 25, 50], long: [20, 2, 25, 50, 75]),
        PublishedRates(model: "gpt-6.1-sol", short: [2, 0.10, 2.50, 5, 10], long: [4, 0.20, 5, 10, 15]),
        PublishedRates(model: "gpt-6-sol", short: [2, 0.20, 2.50, 5, 10], long: [4, 0.40, 5, 10, 15]),
        PublishedRates(model: "gpt-6-luna", short: [0.10, 0.01, 0.125, 0.25, 0.50], long: [0.20, 0.02, 0.25, 0.50, 0.75]),
        PublishedRates(model: "gpt-5.6-sol", short: [5, 0.50, 6.25, 12.50, 30], long: [10, 1, 12.50, 25, 45]),
        PublishedRates(model: "gpt-5.6-terra", short: [2, 0.20, 2.50, 5, 12], long: [4, 0.40, 5, 10, 18]),
        PublishedRates(model: "gpt-5.6-luna", short: [0.20, 0.02, 0.25, 0.50, 1.20], long: [0.40, 0.04, 0.50, 1, 1.80]),
        PublishedRates(model: "gpt-5.5", short: [5, 0.50, 5, 5, 30], long: [10, 1, 10, 10, 45]),
        PublishedRates(model: "gpt-5.4", short: [2.50, 0.25, 2.50, 2.50, 15], long: [5, 0.50, 5, 5, 22.50]),
    ]

    @Test("each GPT model carries its published short and long context rates", arguments: published)
    private func publishedRates(row: PublishedRates) throws {
        let pricing = try #require(ModelPrices.pricing(for: row.model, provider: .codex))
        #expect(rates(pricing.price(forPrompt: 272_000)) == row.short)
        #expect(rates(pricing.price(forPrompt: 272_001)) == row.long)
    }

    @Test("a GPT model published with one rate has no prompt limit", arguments: [
        ("gpt-5.4-mini", ModelPrice.openAI(input: 0.75, cachedInput: 0.075, output: 4.50)),
        ("gpt-5.2", ModelPrice.openAI(input: 1.75, cachedInput: 0.175, output: 14)),
    ])
    func singleRateModels(model: String, published: ModelPrice) {
        #expect(ModelPrices.pricing(for: model, provider: .codex) == ModelPricing(published))
    }

    @Test("a long prompt of a model with no published long rate stays unpriced")
    func unpublishedLongRate() throws {
        let pricing = try #require(ModelPrices.pricing(for: "gpt-5.3-codex", provider: .codex))
        #expect(pricing.tier(forPrompt: 272_000) == .base)
        #expect(pricing.tier(forPrompt: 272_001) == .unpriced)
        #expect(pricing.price(.unpriced) == nil)

        let spend = ModelPrices.spend(
            of: TokenUsage(freshInput: 272_001, output: 1), model: "gpt-5.3-codex", provider: .codex
        )
        #expect(spend.hasUnpricedTokens)
        #expect(spend.cost.total == 0)
    }

    @Test("a cache write costs a quarter more than input from GPT-5.6 on, and the same as input before it")
    func cacheWriteCharge() {
        let written = TokenUsage(cacheWriteShort: 200_000)
        let withPremium = ModelPrices.spend(of: written, model: "gpt-5.6-sol", provider: .codex)
        let atInputRate = ModelPrices.spend(of: written, model: "gpt-5.5", provider: .codex)
        #expect(withPremium.cost.total == 1.25)
        #expect(atInputRate.cost.total == 1)
    }

    @Test("a long request is charged at the long rate for every token in it")
    func longRequest() {
        let spend = ModelPrices.spend(
            of: TokenUsage(freshInput: 100_000, cacheRead: 200_000, cacheWriteShort: 100_000, output: 100_000),
            model: "gpt-6.2-sol",
            provider: .codex
        )
        #expect(abs(spend.cost.total - (0.4 + 0.04 + 0.5 + 1.5)) < 0.000_001)
        #expect(!spend.hasUnpricedTokens)
    }
}
