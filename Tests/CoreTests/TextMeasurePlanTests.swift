import Testing
@testable import Core

@Suite("Measuring a text view for a proposed width")
struct TextMeasurePlanTests {
    @Test("A minimum width probe is answered at the width already laid out, not by relaying at one point")
    func minimumProbeKeepsLaidOutWidth() {
        let plan = TextMeasurePlan.plan(proposed: 0, ideal: 680, laidOut: 520)
        #expect(plan == TextMeasurePlan(layoutWidth: 520, reportedWidth: 1))
    }

    @Test("A minimum width probe before any layout measures at the ideal width")
    func minimumProbeBeforeLayout() {
        #expect(TextMeasurePlan.plan(proposed: 0, ideal: 680, laidOut: 0).layoutWidth == 680)
        #expect(TextMeasurePlan.plan(proposed: 0.5, ideal: 680, laidOut: 0.5).layoutWidth == 680)
    }

    @Test("A width under one point is a minimum probe too")
    func fractionalProbe() {
        #expect(TextMeasurePlan.plan(proposed: 0.4, ideal: 680, laidOut: 300) == TextMeasurePlan(layoutWidth: 300, reportedWidth: 1))
    }

    @Test("A real width is laid out and reported as proposed")
    func realWidth() {
        #expect(TextMeasurePlan.plan(proposed: 400, ideal: 680, laidOut: 520) == TextMeasurePlan(layoutWidth: 400, reportedWidth: 400))
        #expect(TextMeasurePlan.plan(proposed: 1, ideal: 680, laidOut: 520) == TextMeasurePlan(layoutWidth: 1, reportedWidth: 1))
    }

    @Test("No width or an unbounded one measures at the ideal width", arguments: [nil, Double.infinity])
    func idealWidth(_ proposed: Double?) {
        #expect(TextMeasurePlan.plan(proposed: proposed, ideal: 680, laidOut: 520) == TextMeasurePlan(layoutWidth: 680, reportedWidth: 680))
    }

    @Test("Each flush's three proposals keep the laid out width, so nothing already laid out is invalidated")
    func flushProposalsKeepWidth() {
        var laidOut = 0.0
        var widths: [Double] = []
        for _ in 0..<3 {
            for proposed in [0, nil, 680] as [Double?] {
                laidOut = TextMeasurePlan.plan(proposed: proposed, ideal: 680, laidOut: laidOut).layoutWidth
                widths.append(laidOut)
            }
        }
        #expect(Set(widths) == [680])
    }
}
