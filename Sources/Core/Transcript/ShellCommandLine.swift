import Foundation

public struct ShellCommandLine: Sendable, Equatable {
    public enum Operator: String, Sendable, Equatable {
        case and = "&&"
        case or = "||"
        case pipe = "|"
        case sequence = ";"
        case background = "&"
    }

    public struct Segment: Sendable, Equatable {
        public let words: [String]
        public let following: Operator?
    }

    public let segments: [Segment]
    public let setsPipefail: Bool

    public init(_ text: String) {
        segments = Self.split(text)
        setsPipefail = text.contains("pipefail")
    }

    private static let shells: Set<String> = ["sh", "bash", "zsh", "/bin/sh", "/bin/bash", "/bin/zsh"]

    public var innerScript: String? {
        guard segments.count == 1, let words = segments.first?.words, words.count >= 3,
              Self.shells.contains(words[0]) else { return nil }
        let flags = words.dropFirst().prefix { $0.hasPrefix("-") }
        guard flags.contains(where: { $0.contains("c") }), words.count == flags.count + 2 else { return nil }
        return words.last
    }

    static func isAssignment(_ word: String) -> Bool {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return false }
        return word[..<equals].allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    private static let wrappers: Set<String> = ["time", "env", "nice", "command", "exec", "caffeinate", "xcrun", "nohup"]
    private static let launchers: [[String]] = [
        ["bunx"], ["npx"], ["pnpx"], ["pnpm", "exec"], ["uv", "run"], ["poetry", "run"],
        ["pipenv", "run"], ["bundle", "exec"], ["hatch", "run"], ["pdm", "run"],
    ]

    static func program(_ words: [String]) -> [String] {
        var rest = ArraySlice(words)
        while let next = droppingPrefix(rest, afterAWrapper: rest.startIndex != words.startIndex) { rest = next }
        return Array(rest)
    }

    private static func droppingPrefix(_ rest: ArraySlice<String>, afterAWrapper: Bool) -> ArraySlice<String>? {
        guard let head = rest.first else { return nil }
        if isAssignment(head) || wrappers.contains(head) || (afterAWrapper && head.hasPrefix("-")) {
            return rest.dropFirst()
        }
        if head == "timeout" || head == "gtimeout" { return rest.dropFirst(2) }
        return launchers.first { rest.starts(with: $0) }.map { rest.dropFirst($0.count) }
    }

    private static func split(_ text: String) -> [Segment] {
        var segments: [Segment] = []
        var words: [String] = []
        var word = ""
        var hasWord = false
        var quote: Character?
        let characters = Array(text)
        var index = 0

        func endWord() {
            if hasWord { words.append(word) }
            word = ""
            hasWord = false
        }
        func endSegment(_ following: Operator?) {
            endWord()
            if !words.isEmpty || following != nil {
                segments.append(Segment(words: words, following: following))
            }
            words = []
        }

        while index < characters.count {
            let character = characters[index]
            let next = index + 1 < characters.count ? characters[index + 1] : nil
            if let open = quote {
                switch character {
                case open:
                    quote = nil
                case "\\" where open == "\"" && next != nil:
                    word.append(next ?? character)
                    index += 1
                default:
                    word.append(character)
                }
                index += 1
                continue
            }
            switch character {
            case "'", "\"":
                quote = character
                hasWord = true
            case "\\":
                if let next, next != "\n" { word.append(next); hasWord = true }
                index += 1
            case " ", "\t":
                endWord()
            case "\n", ";":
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
            case "&" where next == ">" || word.hasSuffix(">") || (word.isEmpty && words.last?.hasSuffix(">") == true):
                word.append(character)
                hasWord = true
            case "&":
                endSegment(.background)
            default:
                word.append(character)
                hasWord = true
            }
            index += 1
        }
        endSegment(nil)
        return trimmed(segments)
    }

    private static func trimmed(_ segments: [Segment]) -> [Segment] {
        var kept = segments.filter { !$0.words.isEmpty }
        guard let last = kept.last, last.following == .sequence else { return kept }
        kept[kept.count - 1] = Segment(words: last.words, following: nil)
        return kept
    }
}
