import Foundation
import Testing
@testable import Core

struct SyntaxCacheKeyTests {
    @Test("canonically equal source text with different bytes makes different keys")
    func unicodeForms() {
        let composed = "// caf\u{e9}"
        let decomposed = "// cafe\u{301}"
        #expect(composed == decomposed)
        #expect(composed.utf16.count != decomposed.utf16.count)

        let composedKey = SyntaxCacheKey(line: composed, language: .swift, carry: LexState())
        let decomposedKey = SyntaxCacheKey(line: decomposed, language: .swift, carry: LexState())
        #expect(!composedKey.isEqual(decomposedKey))
        #expect(!decomposedKey.isEqual(composedKey))
    }

    @Test("the same line, language and lexer state make equal keys with one hash", arguments: [
        "return value", "// caf\u{e9}", "// cafe\u{301}", "",
    ])
    func sameSource(line: String) {
        let stored = SyntaxCacheKey(line: line, language: .swift, carry: LexState())
        let looked = SyntaxCacheKey(line: line, language: .swift, carry: LexState())
        #expect(stored !== looked)
        #expect(stored.isEqual(looked))
        #expect(stored.hash == looked.hash)
    }

    @Test("the same line inside a block comment makes equal keys with one hash")
    func sameSourceInsideComment() {
        var comment = LexState()
        _ = SyntaxHighlighter.tokenize(line: "/*", language: .swift, carry: &comment)
        #expect(comment != LexState())
        let stored = SyntaxCacheKey(line: "return value", language: .swift, carry: comment)
        let looked = SyntaxCacheKey(line: "return value", language: .swift, carry: comment)
        #expect(stored.isEqual(looked))
        #expect(stored.hash == looked.hash)
    }

    @Test("another line, language or lexer state makes a different key")
    func differentContext() {
        let line = "return value"
        let key = SyntaxCacheKey(line: line, language: .swift, carry: LexState())
        #expect(!key.isEqual(SyntaxCacheKey(line: "return other", language: .swift, carry: LexState())))
        #expect(!key.isEqual(SyntaxCacheKey(line: line, language: .php, carry: LexState())))

        var comment = LexState()
        _ = SyntaxHighlighter.tokenize(line: "/*", language: .swift, carry: &comment)
        #expect(!key.isEqual(SyntaxCacheKey(line: line, language: .swift, carry: comment)))
    }
}
