import Foundation

public enum DictationTidy {
    private static let fillers = #"(?:,\s*)?\b(?:u+h+m*|u+m+|e+r+m*|a+h+|h+m+|m{2,})\b,?"#
    private static let repeats = #"\b((?:\w+\s+){0,4}\w+),?\s+\1\b"#

    public static func tidy(_ spoken: String, opensSentence: Bool = true) -> String {
        var text = spoken.replacingOccurrences(
            of: fillers, with: "", options: [.regularExpression, .caseInsensitive]
        )
        var previous = ""
        while previous != text {
            previous = text
            text = text.replacingOccurrences(of: repeats, with: "$1", options: [.regularExpression, .caseInsensitive])
        }
        text = text
            .replacingOccurrences(of: #"\s+([,.?!])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #",?([.?!])\.+"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #",([.?!])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
        guard opensSentence else { return text }
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
