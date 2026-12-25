import Testing
@testable import Core

@Suite("Two lengths of a reply timed side by side")
struct PairedTimingTests {
    private func timing(_ pairs: [(early: Double, late: Double)]) -> PairedTiming {
        var timing = PairedTiming()
        for pair in pairs { timing.add(early: pair.early, late: pair.late) }
        return timing
    }

    @Test("a machine that slows down half way slows both lengths, and the growth stays what it was")
    func aSlowerMachineIsNotGrowth() {
        let steady = (0..<50).map { _ in (early: 2.0, late: 2.2) }
        let slowed = (0..<50).map { _ in (early: 5.0, late: 5.5) }
        let mixed = timing(steady + slowed)

        #expect(abs(mixed.growth - 1.1) < 0.001)
        #expect(mixed.holds(limit: 1.5, allowance: 0.5))
    }

    @Test("a flush that costs more as the reply grows is caught, on a fast machine and on a slow one", arguments: [1.0, 3.0])
    func growthIsCaught(_ slowness: Double) {
        let growing = timing((0..<100).map { _ in (early: 2.0 * slowness, late: 5.8 * slowness) })

        #expect(abs(growing.growth - 2.9) < 0.001)
        #expect(!growing.holds(limit: 1.5, allowance: 0.5))
    }

    @Test("one interrupted flush does not decide the answer")
    func anOutlierDoesNotDecide() {
        let pairs = (0..<100).map { (early: 2.0, late: $0 == 40 ? 90.0 : 2.0) }
        #expect(timing(pairs).growth == 1)
    }

    @Test("the limit is met at the limit and the allowance, and not past them")
    func theLimitIsExact() {
        #expect(timing([(2, 3.5)]).holds(limit: 1.5, allowance: 0.5))
        #expect(!timing([(2, 3.6)]).holds(limit: 1.5, allowance: 0.5))
    }

    @Test("nothing timed proves nothing")
    func nothingTimedDoesNotHold() {
        #expect(!PairedTiming().holds(limit: 1.5, allowance: 0.5))
        #expect(PairedTiming().growth == 0)
    }
}
