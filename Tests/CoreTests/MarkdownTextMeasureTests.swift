import Testing
@testable import Core

@Suite("Measuring a markdown answer for a proposed width")
struct MarkdownTextMeasureTests {
    private func plan(_ proposed: Double?, shown: Double) -> MarkdownTextMeasure {
        MarkdownTextMeasure.plan(proposed: proposed, ideal: 680, shown: shown)
    }

    @Test("A minimum width probe is answered from the width on screen, not by laying out at one point")
    func minimumProbeUsesShownLayout() {
        #expect(plan(0, shown: 520) == MarkdownTextMeasure(layout: .shown, reportedWidth: 1))
        #expect(plan(0.4, shown: 300) == MarkdownTextMeasure(layout: .shown, reportedWidth: 1))
    }

    @Test("A proposal within a point of the width on screen uses that layout and reports its width, so the frame cannot rewrap it", arguments: [548.0, 548.4, 547.6])
    func shownWidthUsesShownLayout(_ proposed: Double) {
        #expect(plan(proposed, shown: 548) == MarkdownTextMeasure(layout: .shown, reportedWidth: 548))
    }

    @Test("The layout apart is needed only while the answer is not shown at the ideal width")
    func apartLayoutNeeded() {
        #expect(MarkdownTextMeasure.needsApartLayout(ideal: 680, shown: 548))
        #expect(MarkdownTextMeasure.needsApartLayout(ideal: 680, shown: 0))
        #expect(MarkdownTextMeasure.needsApartLayout(ideal: 680, shown: 681))
        #expect(!MarkdownTextMeasure.needsApartLayout(ideal: 680, shown: 680))
        #expect(!MarkdownTextMeasure.needsApartLayout(ideal: 680, shown: 680.6))
        #expect(!MarkdownTextMeasure.needsApartLayout(ideal: 0, shown: 1))
    }

    @Test("The ideal width is measured apart, so the layout on screen keeps its width", arguments: [nil, Double.infinity, Double.nan, 680])
    func idealMeasuredApart(_ proposed: Double?) {
        #expect(plan(proposed, shown: 548) == MarkdownTextMeasure(layout: .apart(680), reportedWidth: 680))
    }

    @Test("At the ideal width on screen the ideal probe uses the layout on screen")
    func idealShown() {
        #expect(plan(nil, shown: 680) == MarkdownTextMeasure(layout: .shown, reportedWidth: 680))
    }

    @Test("Another real width resizes the layout on screen, which the frame then follows", arguments: [400.0, 900, 1, 549])
    func otherWidthResizes(_ proposed: Double) {
        #expect(plan(proposed, shown: 548) == MarkdownTextMeasure(layout: .resized(proposed), reportedWidth: proposed))
    }

    @Test("Before the answer is on screen probes measure apart at the ideal width and a real width lays it out")
    func beforeShown() {
        #expect(plan(0, shown: 0) == MarkdownTextMeasure(layout: .apart(680), reportedWidth: 1))
        #expect(plan(nil, shown: 0.5) == MarkdownTextMeasure(layout: .apart(680), reportedWidth: 680))
        #expect(plan(500, shown: 0) == MarkdownTextMeasure(layout: .resized(500), reportedWidth: 500))
    }

    @Test("A width on screen of exactly one point is a real width")
    func onePointShown() {
        #expect(plan(0, shown: 1) == MarkdownTextMeasure(layout: .shown, reportedWidth: 1))
    }

    @Test("An ideal width under one point is held at one")
    func idealFloor() {
        #expect(MarkdownTextMeasure.plan(proposed: nil, ideal: 0, shown: 0) == MarkdownTextMeasure(layout: .apart(1), reportedWidth: 1))
    }

    @Test("A streaming pass never resizes the layout on screen, at, under or over the ideal width", arguments: [680.0, 548, 900])
    func passNeverResizes(_ shown: Double) {
        let layouts = [0, 680, nil, shown].map { plan($0, shown: shown).layout }
        #expect(!layouts.contains { if case .resized = $0 { return true } else { return false } })
    }

    @Test("Each step of a live resize resizes once and keeps the ideal apart")
    func liveResizeStep() {
        let layouts = [0, 680, nil, 600].map { plan($0, shown: 548).layout }
        #expect(layouts == [.shown, .apart(680), .apart(680), .resized(600)])
    }
}
