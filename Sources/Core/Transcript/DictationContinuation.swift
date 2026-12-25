import Foundation

enum DictationContinuation {
    private struct Word {
        var key: String
        var start: String.Index
    }

    static func text(in transcript: String, after settled: String) -> String {
        guard !settled.isEmpty else { return transcript.trimmingCharacters(in: .whitespacesAndNewlines) }
        let spoken = words(of: transcript)
        let count = settledCount(of: words(of: settled).map(\.key), in: spoken.map(\.key))
        guard count < spoken.count else { return "" }
        return transcript[spoken[count].start...].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func words(of transcript: String) -> [Word] {
        transcript.split(whereSeparator: \.isWhitespace).flatMap { chunk in
            var words: [Word] = []
            transcript.enumerateSubstrings(
                in: chunk.startIndex..<chunk.endIndex, options: .byWords
            ) { word, range, _, _ in
                guard let word else { return }
                words.append(Word(key: key(for: word), start: words.isEmpty ? chunk.startIndex : range.lowerBound))
            }
            return words.isEmpty ? [Word(key: String(chunk), start: chunk.startIndex)] : words
        }
    }

    private static func key(for word: String) -> String {
        word.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    private static func settledCount(of settled: [String], in spoken: [String]) -> Int {
        let shared = zip(settled, spoken).prefix { $0 == $1 }.count
        let closed = Array(settled.dropFirst(shared))
        let heard = Array(spoken.dropFirst(shared))
        guard !closed.isEmpty else { return shared }

        let costs = revisionCosts(from: closed, to: heard)
        let likeliest = costs.indices.min { left, right in
            rank(left, costs: costs, closed: closed, heard: heard) < rank(right, costs: costs, closed: closed, heard: heard)
        }
        return shared + (likeliest ?? 0)
    }

    private static func rank(_ count: Int, costs: [Int], closed: [String], heard: [String]) -> (Int, Int, Int) {
        let endsOnClosedWord = count > 0 && heard[count - 1] == closed.last
        return (costs[count], endsOnClosedWord ? 0 : 1, abs(count - closed.count))
    }

    private static func isJoined(_ word: String, from first: String, _ second: String) -> Bool {
        word.utf8.count == first.utf8.count + second.utf8.count && word.hasPrefix(first) && word.hasSuffix(second)
    }

    private static func revisionCosts(from closed: [String], to heard: [String]) -> [Int] {
        var beforePrevious: [Int] = []
        var previous = Array(0...heard.count)
        for row in closed.indices {
            var current = [row + 1]
            for column in heard.indices {
                let replaced = previous[column] + (closed[row] == heard[column] ? 0 : 1)
                var cost = min(replaced, previous[column + 1] + 1, current[column] + 1)
                if column > 0, isJoined(closed[row], from: heard[column - 1], heard[column]) {
                    cost = min(cost, previous[column - 1])
                }
                if row > 0, isJoined(heard[column], from: closed[row - 1], closed[row]) {
                    cost = min(cost, beforePrevious[column])
                }
                current.append(cost)
            }
            beforePrevious = previous
            previous = current
        }
        return previous
    }
}
