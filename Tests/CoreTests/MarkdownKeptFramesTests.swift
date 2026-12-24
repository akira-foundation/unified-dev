import Foundation
import Testing
@testable import Core

@Suite("Which measured block frames a streaming flush keeps")
struct MarkdownKeptFramesTests {
    @Test("blocks that end before the kept text keep their frames")
    func blocksBeforeKeptText() {
        #expect(MarkdownKeptFrames.count(ends: [10, 40, 90], keptLength: 50, measured: 3) == 2)
    }

    @Test("a block that ends where the kept text ends is measured again, since its closing line break is new")
    func blockEndingAtTheBoundary() {
        #expect(MarkdownKeptFrames.count(ends: [10, 50], keptLength: 50, measured: 2) == 1)
    }

    @Test("nothing is kept without kept text")
    func nothingKept() {
        #expect(MarkdownKeptFrames.count(ends: [10, 20], keptLength: 0, measured: 2) == 0)
    }

    @Test("no more frames are kept than were measured")
    func boundedByMeasured() {
        #expect(MarkdownKeptFrames.count(ends: [10, 20, 30], keptLength: 100, measured: 1) == 1)
    }

    @Test("a block after one that crosses the boundary is not kept")
    func orderedPrefixOnly() {
        #expect(MarkdownKeptFrames.count(ends: [10, 60, 20], keptLength: 50, measured: 3) == 1)
    }
}
