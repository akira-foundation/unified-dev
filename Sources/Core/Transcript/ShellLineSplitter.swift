import Foundation

struct ShellLineSplitter {
    private typealias Segment = ShellCommandLine.Segment
    private typealias Operator = ShellCommandLine.Operator

    private let characters: [Character]
    private var index = 0
    private var segments: [Segment] = []
    private var words: [String] = []
    private var word = ""
    private var hasWord = false
    private var heredocs: [String] = []

    init(_ characters: [Character]) {
        self.characters = characters
    }

    mutating func run() -> [ShellCommandLine.Segment] {
        while index < characters.count { step() }
        endSegment(nil)
        var kept = segments.filter { !$0.words.isEmpty }
        if let last = kept.last, last.following == .sequence {
            kept[kept.count - 1] = Segment(words: last.words, following: nil)
        }
        return kept
    }

    private func peek(_ offset: Int) -> Character? {
        index + offset < characters.count ? characters[index + offset] : nil
    }

    private mutating func step() {
        let character = characters[index]
        let next = peek(1)
        switch character {
        case "'", "\"":
            readQuoted(closingWith: character)
            return
        case "\\":
            if let next, next != "\n" { append(next) }
            index += 2
            return
        case "#" where !hasWord:
            skipComment()
            return
        case "$" where next == "(":
            keepSubstitution { $0.skipSubstitution() }
            return
        case "`":
            keepSubstitution { $0.skipBackticks() }
            return
        case "<" where next == "<" && peek(2) == "<":
            word.append(contentsOf: "<<<")
            hasWord = true
            index += 3
            return
        case "<" where next == "<":
            if let delimiter = readHeredocDelimiter() { heredocs.append(delimiter) }
            return
        case "\n":
            endSegment(.sequence)
            index += 1
            skipBodies(of: heredocs)
            heredocs = []
            return
        case " ", "\t":
            endWord()
        case ";":
            endSegment(.sequence)
        case "&" where next == "&":
            endSegment(.and)
            index += 1
        case "|" where next == "|":
            endSegment(.or)
            index += 1
        case "|":
            endSegment(.pipe)
            if next == "&" { index += 1 }
        case "&" where next == ">" || word.hasSuffix(">") || (!hasWord && words.last?.hasSuffix(">") == true):
            append(character)
        case "&":
            endSegment(.background)
        default:
            append(character)
        }
        index += 1
    }

    private mutating func append(_ character: Character) {
        word.append(character)
        hasWord = true
    }

    private mutating func endWord() {
        if hasWord { words.append(word) }
        word = ""
        hasWord = false
    }

    private mutating func endSegment(_ following: Operator?) {
        endWord()
        if !words.isEmpty || following != nil { segments.append(Segment(words: words, following: following)) }
        words = []
    }

    private mutating func readQuoted(closingWith open: Character) {
        hasWord = true
        index += 1
        while index < characters.count {
            let character = characters[index]
            if character == open {
                index += 1
                return
            }
            if open == "\"", character == "$", peek(1) == "(" {
                keepSubstitution { $0.skipSubstitution() }
                continue
            }
            let escapes = character == "\\" && open == "\"" && index + 1 < characters.count
            append(escapes ? characters[index + 1] : character)
            index += escapes ? 2 : 1
        }
    }

    private mutating func keepSubstitution(_ skip: (inout Self) -> Void) {
        let start = index
        skip(&self)
        characters[start..<min(index, characters.count)].forEach { append($0) }
        hasWord = true
    }

    private mutating func skipBackticks() {
        index += 1
        while index < characters.count, characters[index] != "`" {
            index += characters[index] == "\\" ? 2 : 1
        }
        index += 1
    }

    private mutating func skipComment() {
        while index < characters.count, characters[index] != "\n" { index += 1 }
    }

    private static let delimiterEnds: Set<Character> = [" ", "\t", "\n", ";", "|", "&", "<", ">", ")"]

    private mutating func readHeredocDelimiter() -> String? {
        index += 2
        if peek(0) == "-" { index += 1 }
        while let blank = peek(0), blank == " " || blank == "\t" { index += 1 }
        var delimiter = ""
        while let character = peek(0), !Self.delimiterEnds.contains(character) {
            if character != "'", character != "\"" { delimiter.append(character) }
            index += 1
        }
        guard let first = delimiter.first, first.isLetter || first == "_" else { return nil }
        return delimiter
    }

    private mutating func skipBodies(of delimiters: [String]) {
        for delimiter in delimiters {
            while index < characters.count {
                let start = index
                while index < characters.count, characters[index] != "\n" { index += 1 }
                let line = String(characters[start..<index]).trimmingCharacters(in: .whitespaces)
                index += 1
                if line == delimiter { break }
            }
        }
    }

    private mutating func skipSubstitution() {
        index += 2
        var depth = 1
        var pending: [String] = []
        while index < characters.count {
            let character = characters[index]
            switch character {
            case "(":
                depth += 1
            case ")":
                depth -= 1
                if depth == 0 {
                    index += 1
                    return
                }
            case "'", "\"":
                skipQuoted(closingWith: character)
                continue
            case "\\":
                index += 1
            case "<" where peek(1) == "<" && peek(2) != "<":
                if let delimiter = readHeredocDelimiter() { pending.append(delimiter) }
                continue
            case "\n" where !pending.isEmpty:
                index += 1
                skipBodies(of: pending)
                pending = []
                continue
            default:
                break
            }
            index += 1
        }
    }

    private mutating func skipQuoted(closingWith open: Character) {
        index += 1
        while index < characters.count, characters[index] != open {
            index += characters[index] == "\\" && open == "\"" ? 2 : 1
        }
        index += 1
    }
}
