import Testing
@testable import Core

@Suite("Measuring a markdown answer for a proposed width")
struct MarkdownTextMeasureTests {
    private func plan(_ proposed: Double?, shown: Double) -> MarkdownTextMeasure {
        MarkdownTextMeasure.plan(proposed: proposed, ideal: 680, shown: shown)
    }

    @Test("A minimum width probe is answered from the width on screen, not by laying out at one point")
    func minimumProbeUsesShownLayout() {
        #expect(plan(0, shown: 520) == MarkdownTextMeasure(layoutWidth: 520, reportedWidth: 1, usesShownLayout: true))
        #expect(plan(0.4, shown: 300) == MarkdownTextMeasure(layoutWidth: 300, reportedWidth: 1, usesShownLayout: true))
    }

    @Test("A proposal at the width on screen uses the layout on screen")
    func shownWidthUsesShownLayout() {
        #expect(plan(548, shown: 548) == MarkdownTextMeasure(layoutWidth: 548, reportedWidth: 548, usesShownLayout: true))
    }

    @Test("Any other width is measured apart, so the layout on screen keeps its width", arguments: [680.0, 400, 900, 1])
    func otherWidthMeasuredApart(_ proposed: Double) {
        #expect(plan(proposed, shown: 548) == MarkdownTextMeasure(layoutWidth: proposed, reportedWidth: proposed, usesShownLayout: false))
    }

    @Test("An ideal size probe measures at the ideal width", arguments: [nil, Double.infinity, Double.nan])
    func idealProbe(_ proposed: Double?) {
        #expect(plan(proposed, shown: 548) == MarkdownTextMeasure(layoutWidth: 680, reportedWidth: 680, usesShownLayout: false))
        #expect(plan(proposed, shown: 680) == MarkdownTextMeasure(layoutWidth: 680, reportedWidth: 680, usesShownLayout: true))
    }

    @Test("Before the answer is on screen nothing uses its layout")
    func beforeShown() {
        #expect(plan(0, shown: 0) == MarkdownTextMeasure(layoutWidth: 680, reportedWidth: 1, usesShownLayout: false))
        #expect(plan(0, shown: 0.5) == MarkdownTextMeasure(layoutWidth: 680, reportedWidth: 1, usesShownLayout: false))
        #expect(plan(500, shown: 0) == MarkdownTextMeasure(layoutWidth: 500, reportedWidth: 500, usesShownLayout: false))
    }

    @Test("A width on screen of exactly one point is a real width")
    func onePointShown() {
        #expect(plan(0, shown: 1) == MarkdownTextMeasure(layoutWidth: 1, reportedWidth: 1, usesShownLayout: true))
    }

    @Test("An ideal width under one point is held at one")
    func idealFloor() {
        #expect(MarkdownTextMeasure.plan(proposed: nil, ideal: 0, shown: 0) == MarkdownTextMeasure(layoutWidth: 1, reportedWidth: 1, usesShownLayout: false))
    }

    @Test("A pass's proposals, at, under or over the ideal, never ask the layout on screen for another width", arguments: [680.0, 548, 900])
    func passNeverMovesShownLayout(_ shown: Double) {
        let widths = [0, 680, nil, shown].map { plan($0, shown: shown) }.filter(\.usesShownLayout).map(\.layoutWidth)
        #expect(!widths.isEmpty && Set(widths) == [shown])
    }
}
