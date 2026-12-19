import Testing
@testable import Core

@Suite("Which widths a markdown answer keeps a measuring layout for")
struct MarkdownMeasureWidthsTests {
    @Test("Widths within the capacity are all kept, most recent first")
    func keepsWithinCapacity() {
        var widths = MarkdownMeasureWidths(capacity: 2)
        let first = widths.use(680)
        let second = widths.use(400)
        #expect(first.isEmpty && second.isEmpty)
        #expect(widths.widths == [400, 680])
    }

    @Test("A width used again moves to the front and evicts nothing")
    func reuseMovesToFront() {
        var widths = MarkdownMeasureWidths(capacity: 2)
        _ = widths.use(680)
        _ = widths.use(400)
        let evicted = widths.use(680)
        #expect(evicted.isEmpty)
        #expect(widths.widths == [680, 400])
    }

    @Test("A new width past the capacity evicts the least recently used one")
    func evictsLeastRecent() {
        var widths = MarkdownMeasureWidths(capacity: 2)
        _ = widths.use(680)
        _ = widths.use(400)
        _ = widths.use(680)
        let evicted = widths.use(900)
        #expect(evicted == [400])
        #expect(widths.widths == [900, 680])
    }

    @Test("A capacity under one keeps one width")
    func capacityFloor() {
        var widths = MarkdownMeasureWidths(capacity: 0)
        _ = widths.use(680)
        let evicted = widths.use(400)
        #expect(evicted == [680])
        #expect(widths.widths == [400])
    }
}
