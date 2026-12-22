import Foundation
import Testing
@testable import Core

@Suite("What a streamed answer keeps from its last draw")
struct MarkdownSettledPrefixTests {
    private func pieces(_ markdown: String) -> [MarkdownPiece] {
        MarkdownPieces.flatten(MarkdownParser.parse(markdown))
    }

    private func starts(_ pieces: [MarkdownPiece]) -> [Int: Int] {
        var starts: [Int: Int] = [:]
        for root in Set(pieces.map(\.root)) { starts[root] = root * 100 }
        return starts
    }

    @Test("Text growing in the last block keeps every block before it")
    func growingTailKeepsSettledBlocks() {
        let old = pieces("# Title\n\nFirst paragraph.\n\nSecond")
        let new = pieces("# Title\n\nFirst paragraph.\n\nSecond paragraph grows")
        let prefix = MarkdownSettledPrefix.between(old, new, rootStarts: starts(old), length: 250)
        #expect(prefix == MarkdownSettledPrefix(pieces: 2, boundary: 2, length: 200))
    }

    @Test("A new block after unchanged ones keeps all of them and starts at the old end")
    func appendedBlockKeepsAll() {
        let old = pieces("One\n\nTwo")
        let new = pieces("One\n\nTwo\n\nThree")
        let prefix = MarkdownSettledPrefix.between(old, new, rootStarts: starts(old), length: 180)
        #expect(prefix == MarkdownSettledPrefix(pieces: 2, boundary: 2, length: 180))
    }

    @Test("When the old and new answers part under different blocks, the earlier block is where redrawing starts")
    func partingUnderDifferentBlocks() {
        let old = pieces("One\n\n- a\n\nTwo")
        let new = pieces("One\n\n- a\n- b\n\nTwo")
        let prefix = MarkdownSettledPrefix.between(old, new, rootStarts: starts(old), length: 250)
        #expect(prefix == MarkdownSettledPrefix(pieces: 1, boundary: 1, length: 100))
    }

    @Test("An unchanged answer keeps every piece and its whole length")
    func unchangedKeepsAll() {
        let same = pieces("One\n\n- a\n- b")
        let prefix = MarkdownSettledPrefix.between(same, same, rootStarts: starts(same), length: 160)
        #expect(prefix == MarkdownSettledPrefix(pieces: same.count, boundary: 2, length: 160))
    }

    @Test("A change in the first block keeps nothing")
    func changedFirstBlock() {
        let old = pieces("One\n\nTwo")
        let new = pieces("Uno\n\nTwo")
        #expect(MarkdownSettledPrefix.between(old, new, rootStarts: starts(old), length: 180) == nil)
    }

    @Test("A list growing an item is redrawn from the list, not from the item")
    func listItemRedrawsWholeList() {
        let old = pieces("Intro\n\n- A\n- B")
        let new = pieces("Intro\n\n- A\n- B more")
        let prefix = MarkdownSettledPrefix.between(old, new, rootStarts: starts(old), length: 160)
        #expect(prefix == MarkdownSettledPrefix(pieces: 1, boundary: 1, length: 100))
    }

    @Test("Pieces known to be shared are not compared again, and the kept prefix is the same")
    func sharedPiecesAreTrusted() {
        let old = pieces("One\n\n- a\n- b\n\nTwo")
        let new = pieces("One\n\n- a\n- b\n\nTwo grows")
        let compared = MarkdownSettledPrefix.between(old, new, rootStarts: starts(old), length: 250)
        for shared in 0...3 {
            #expect(MarkdownSettledPrefix.between(old, new, shared: shared, rootStarts: starts(old), length: 250) == compared)
        }
        let renamed = pieces("Uno\n\n- a\n- b\n\nTwo grows")
        #expect(MarkdownSettledPrefix.between(old, renamed, shared: 3, rootStarts: starts(old), length: 250) == compared)
    }

    @Test("Specs of kept blocks lead, and the ones after them are dropped")
    func leadingSpecs() {
        #expect(MarkdownSettledPrefix.leading([1, 4, 9]) { $0 <= 4 } == [1, 4])
        #expect(MarkdownSettledPrefix.leading([5, 9]) { $0 <= 4 }.isEmpty)
        #expect(MarkdownSettledPrefix.leading([1, 2]) { $0 <= 4 } == [1, 2])
    }

    @Test("An empty kept length keeps nothing")
    func emptyLength() {
        let old = pieces("One")
        let new = pieces("One\n\nTwo")
        #expect(MarkdownSettledPrefix.between(old, new, rootStarts: [:], length: 0) == nil)
    }

    @Test("A splice replaces only what follows the kept text")
    func spliceReplacesTail() {
        let splice = MarkdownSettledPrefix.splice(kept: 100, shown: 140, built: 170)
        #expect(splice?.replaced == NSRange(location: 100, length: 40))
        #expect(splice?.added == NSRange(location: 100, length: 70))
    }

    @Test("A splice that keeps all of the shown text only appends")
    func spliceAppends() {
        let splice = MarkdownSettledPrefix.splice(kept: 180, shown: 180, built: 230)
        #expect(splice?.replaced == NSRange(location: 180, length: 0))
        #expect(splice?.added == NSRange(location: 180, length: 50))
    }

    @Test(
        "A kept length the shown or built text cannot hold is redrawn whole",
        arguments: [(0, 10, 10), (11, 10, 20), (11, 20, 10)]
    )
    func impossibleSplice(_ values: (kept: Int, shown: Int, built: Int)) {
        #expect(MarkdownSettledPrefix.splice(kept: values.kept, shown: values.shown, built: values.built) == nil)
    }
}
