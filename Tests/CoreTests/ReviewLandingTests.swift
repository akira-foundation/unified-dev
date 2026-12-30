import Testing
@testable import Core

@Suite("Settling the review on a jump destination")
struct ReviewLandingTests {
    @Test("a quiet destination that is not in place is jumped to again instead of settling")
    func missedDestinationRetries() {
        var landing = ReviewLanding()
        landing.begin()
        let step = landing.quietPeriodElapsed(.missed)
        #expect(step == .jumpAgain)
        #expect(!landing.isSettled)
    }

    @Test("a destination already in place settles without a second jump")
    func landedDestinationSettles() {
        var landing = ReviewLanding()
        landing.begin()
        let step = landing.quietPeriodElapsed(.landed)
        #expect(step == .settle)
        #expect(landing.isSettled)
        #expect(landing.retries == 0)
    }

    @Test("a file still loading neither settles the review nor spends a retry")
    func loadingDestinationIsWaitedFor() {
        var landing = ReviewLanding()
        landing.begin()
        for _ in 0..<10 {
            let step = landing.quietPeriodElapsed(.loading)
            #expect(step == .wait)
        }
        #expect(!landing.isSettled)
        #expect(landing.retries == 0)
        let step = landing.quietPeriodElapsed(.landed)
        #expect(step == .settle)
    }

    @Test("a file in place whose text is not drawn does not count as landed")
    func undrawnDestinationRetries() {
        var landing = ReviewLanding()
        landing.begin()
        let step = landing.quietPeriodElapsed(.undrawn)
        #expect(step == .jumpAgain)
        #expect(!landing.isSettled)
    }

    @Test("a landing that was settled before does not settle the review once the file is gone")
    func earlierLandingDoesNotCount() {
        var landing = ReviewLanding()
        landing.begin()
        _ = landing.quietPeriodElapsed(.landed)
        landing.reopen()
        let step = landing.quietPeriodElapsed(.missed)
        #expect(step == .jumpAgain)
        #expect(!landing.isSettled)
    }

    @Test("a destination that never lands stops being chased after the retry limit")
    func retriesAreBounded() {
        var landing = ReviewLanding()
        landing.begin()
        var steps: [ReviewLanding.Step] = []
        while !landing.isSettled, steps.count < 100 { steps.append(landing.quietPeriodElapsed(.missed)) }
        #expect(steps == [.jumpAgain, .jumpAgain, .startOver, .startOver, .settle])
        #expect(landing.retries == ReviewLanding.retryLimit)
    }

    @Test("a file that becomes ready after every jump does not renew the limit")
    func reopeningKeepsTheLimit() {
        var landing = ReviewLanding()
        landing.begin()
        var jumps = 0
        for _ in 0..<100 where landing.quietPeriodElapsed(.missed) != .settle {
            jumps += 1
            landing.reopen()
        }
        #expect(jumps == ReviewLanding.retryLimit)
    }

    @Test("a retry leaves for a file other than the destination, even when that is the first", arguments: [
        ("c", ["a", "b", "c"], "a"), ("a", ["a", "b", "c"], "b"), ("a", ["a"], nil), ("a", [], nil),
    ] as [(String, [String], String?)])
    func detourLeavesTheDestination(destination: String, paths: [String], expected: String?) {
        #expect(ReviewLanding.detour(from: destination, in: paths) == expected)
    }

    @Test("a new jump gets its own retries")
    func beginResets() {
        var landing = ReviewLanding()
        landing.begin()
        while !landing.isSettled { _ = landing.quietPeriodElapsed(.missed) }
        landing.begin()
        #expect(!landing.isSettled)
        #expect(landing.retries == 0)
        let step = landing.quietPeriodElapsed(.missed)
        #expect(step == .jumpAgain)
    }

    @Test("the first misses are corrected at once and the later ones wait for a quiet review")
    func quickRetriesComeFirst() {
        var landing = ReviewLanding()
        landing.begin()
        var waits: [Duration] = []
        while !landing.isSettled {
            waits.append(landing.missedPeriod)
            _ = landing.quietPeriodElapsed(.missed)
        }
        #expect(waits.prefix(2).allSatisfy { $0 <= .milliseconds(100) })
        #expect(waits.dropFirst(2).allSatisfy { $0 == ReviewLanding.quietPeriod })
    }
}
