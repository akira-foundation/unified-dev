extension ModelPrice {
    public static func openAI(input: Double, cachedInput: Double, output: Double) -> ModelPrice {
        ModelPrice(
            input: input,
            cacheWriteShort: input,
            cacheWriteLong: input,
            cacheRead: cachedInput,
            output: output
        )
    }
}

extension ModelPrices {
    public static let shortContextLimit = 272_000

    public static let openAI: [String: ModelPricing] = [
        "gpt-6.3-astra": byContext(
            short: ModelPrice(input: 8, cacheWriteShort: 10, cacheWriteLong: 20, cacheRead: 0.40, output: 40),
            long: ModelPrice(input: 16, cacheWriteShort: 20, cacheWriteLong: 40, cacheRead: 0.80, output: 60)
        ),
        "gpt-6.2-astra": byContext(
            short: ModelPrice(input: 8, cacheWriteShort: 10, cacheWriteLong: 20, cacheRead: 0.40, output: 40),
            long: ModelPrice(input: 16, cacheWriteShort: 20, cacheWriteLong: 40, cacheRead: 0.80, output: 60)
        ),
        "gpt-6.2-sol": byContext(
            short: ModelPrice(input: 2, cacheWriteShort: 2.50, cacheWriteLong: 5, cacheRead: 0.10, output: 10),
            long: ModelPrice(input: 4, cacheWriteShort: 5, cacheWriteLong: 10, cacheRead: 0.20, output: 15)
        ),
        "gpt-6.1-terra": byContext(
            short: ModelPrice(input: 1, cacheWriteShort: 1.25, cacheWriteLong: 2.50, cacheRead: 0.05, output: 5),
            long: ModelPrice(input: 2, cacheWriteShort: 2.50, cacheWriteLong: 5, cacheRead: 0.10, output: 7.50)
        ),
        "gpt-6-astra": byContext(
            short: ModelPrice(input: 10, cacheWriteShort: 12.50, cacheWriteLong: 25, cacheRead: 1, output: 50),
            long: ModelPrice(input: 20, cacheWriteShort: 25, cacheWriteLong: 50, cacheRead: 2, output: 75)
        ),
        "gpt-6.1-sol": byContext(
            short: ModelPrice(input: 2, cacheWriteShort: 2.50, cacheWriteLong: 5, cacheRead: 0.10, output: 10),
            long: ModelPrice(input: 4, cacheWriteShort: 5, cacheWriteLong: 10, cacheRead: 0.20, output: 15)
        ),
        "gpt-6-sol": byContext(
            short: ModelPrice(input: 2, cacheWriteShort: 2.50, cacheWriteLong: 5, cacheRead: 0.20, output: 10),
            long: ModelPrice(input: 4, cacheWriteShort: 5, cacheWriteLong: 10, cacheRead: 0.40, output: 15)
        ),
        "gpt-6-luna": byContext(
            short: ModelPrice(input: 0.10, cacheWriteShort: 0.125, cacheWriteLong: 0.25, cacheRead: 0.01, output: 0.50),
            long: ModelPrice(input: 0.20, cacheWriteShort: 0.25, cacheWriteLong: 0.50, cacheRead: 0.02, output: 0.75)
        ),
        "gpt-5.6-sol": byContext(
            short: ModelPrice(input: 5, cacheWriteShort: 6.25, cacheWriteLong: 12.50, cacheRead: 0.50, output: 30),
            long: ModelPrice(input: 10, cacheWriteShort: 12.50, cacheWriteLong: 25, cacheRead: 1, output: 45)
        ),
        "gpt-5.6-terra": byContext(
            short: ModelPrice(input: 2, cacheWriteShort: 2.50, cacheWriteLong: 5, cacheRead: 0.20, output: 12),
            long: ModelPrice(input: 4, cacheWriteShort: 5, cacheWriteLong: 10, cacheRead: 0.40, output: 18)
        ),
        "gpt-5.6-luna": byContext(
            short: ModelPrice(input: 0.20, cacheWriteShort: 0.25, cacheWriteLong: 0.50, cacheRead: 0.02, output: 1.20),
            long: ModelPrice(input: 0.40, cacheWriteShort: 0.50, cacheWriteLong: 1, cacheRead: 0.04, output: 1.80)
        ),
        "gpt-5.5": byContext(
            short: .openAI(input: 5, cachedInput: 0.50, output: 30),
            long: .openAI(input: 10, cachedInput: 1, output: 45)
        ),
        "gpt-5.4": byContext(
            short: .openAI(input: 2.50, cachedInput: 0.25, output: 15),
            long: .openAI(input: 5, cachedInput: 0.50, output: 22.50)
        ),
        "gpt-5.4-mini": ModelPricing(.openAI(input: 0.75, cachedInput: 0.075, output: 4.50)),
        "gpt-5.2": ModelPricing(.openAI(input: 1.75, cachedInput: 0.175, output: 14)),
        "gpt-5.3-codex": byContext(
            short: .openAI(input: 1.75, cachedInput: 0.175, output: 14),
            long: nil
        ),
    ]

    private static func byContext(short: ModelPrice, long: ModelPrice?) -> ModelPricing {
        ModelPricing(short, aboveTokens: shortContextLimit, abovePrice: long)
    }
}
