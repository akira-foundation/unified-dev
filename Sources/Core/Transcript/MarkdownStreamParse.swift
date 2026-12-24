import Foundation

public struct MarkdownStreamParse: Sendable {
    private var settledSource = ""
    private var settledBlocks: [MarkdownBlock] = []
    private var settledPieces = MarkdownPieces.Flattener()

    public private(set) var settledCharacters = 0

    public var settledPieceCount: Int { settledPieces.pieces.count }

    public init() {}

    public mutating func blocks(for text: String) -> [MarkdownBlock] {
        read(text).blocks
    }

    public mutating func read(_ text: String) -> (blocks: [MarkdownBlock], pieces: [MarkdownPiece], shared: Int) {
        if !MarkdownStreamSource.continues(text, settled: settledSource) { self = MarkdownStreamParse() }
        let shared = settledPieceCount
        let source = String(decoding: text.utf8.dropFirst(settledSource.utf8.count), as: UTF8.self)
        let lines = MarkdownParser.normalized(source).components(separatedBy: "\n")
        let parsed = MarkdownParser.parse(lines: lines)
        let cut = parsed.starts.indices.dropFirst().last { Self.settles(at: parsed.starts[$0], in: lines) }
        var flattener = settledPieces
        var settling: MarkdownPieces.Flattener?
        for (offset, block) in parsed.blocks.enumerated() {
            if offset == cut { settling = flattener }
            flattener.append(block)
        }
        let read = (blocks: settledBlocks + parsed.blocks, pieces: flattener.pieces, shared: shared)
        if let cut, let settling {
            let line = parsed.starts[cut]
            settledSource += MarkdownStreamSource.prefix(of: source, lines: line)
            settledCharacters += lines[..<line].reduce(0) { $0 + $1.utf8.count + 1 }
            settledBlocks += parsed.blocks[..<cut]
            settledPieces = settling
        }
        return read
    }

    private static func settles(at line: Int, in lines: [String]) -> Bool {
        line > 0 && line < lines.count - 1 && MarkdownParser.isBlankLine(lines[line - 1])
    }
}
