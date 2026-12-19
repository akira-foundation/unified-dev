import CoreGraphics
import Testing
@testable import Core

@Suite("Which rows of a review diff wait off screen, and how tall they stand")
struct DeferredDiffLayoutTests {
    @Test("a hunk band defers at one row's height")
    func bandDefers() {
        #expect(DeferredDiffLayout.height(of: .band, rowHeight: 17) == 17)
    }

    @Test("a run of code defers at the sum of its measured lines")
    func codeDefers() {
        #expect(DeferredDiffLayout.height(of: .code([17, 34, 17]), rowHeight: 17) == 68)
    }

    @Test("a row whose height only drawing can tell stays live")
    func liveStays() {
        #expect(DeferredDiffLayout.height(of: .live, rowHeight: 17) == nil)
    }

    @Test("every hunk's band gets a block, however many hunks there are")
    func everyBandDefers() {
        let rows = (0..<60).flatMap { hunk -> [(id: String, row: DeferredDiffLayout.Row)] in
            [("header-\(hunk)", .band), ("linerun-\(hunk)", .code([17, 17, 17])), ("gap-\(hunk)", .band)]
        }
        let layout = DeferredDiffLayout(rows: rows, rowHeight: 17)
        #expect(layout.blocks.count == 180)
        #expect((0..<60).allSatisfy { layout.blocks["header-\($0)"] == 17 })
    }

    @Test("the height counts every deferred block and leaves live rows to draw their own")
    func heightSumsBlocks() {
        let layout = DeferredDiffLayout(
            rows: [("header-0", .band), ("linerun-1", .code([17, 51])), ("band-a", .live)], rowHeight: 17
        )
        #expect(layout.height == 85)
        #expect(layout.blocks["band-a"] == nil)
    }
}
