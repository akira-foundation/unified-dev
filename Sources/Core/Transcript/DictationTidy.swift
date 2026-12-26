import Foundation

public enum DictationTidy {
    private struct Language {
        var fillers: String
        var saysRepeatsOnce = false
    }

    private static let languages = [
        "en": Language(fillers: #"u+h+m*|u+m+|e+r+m*|a+h+|h+m+|m{2,}"#, saysRepeatsOnce: true),
        "pt": Language(fillers: #"ã{2,}h*n*|ã+h+n*|h+ã+n*|a+h+[nm]+|h+u+m+|h+m{2,}"#)
    ]
    private static let repeats = #"\b((?:\w+\s+){0,4}\w+),?\s+\1\b"#

    public static func tidy(_ spoken: String, heardIn locale: Locale?, opensSentence: Bool = true) -> String {
        let language = locale?.language.languageCode.flatMap { languages[$0.identifier] }
        let text = (language.map { cleaned(spoken, for: $0) } ?? spoken)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard opensSentence else { return text }
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private static func cleaned(_ spoken: String, for language: Language) -> String {
        let text = spoken.replacingOccurrences(
            of: #"(?:,\s*)?\b(?:\#(language.fillers))\b,?"#, with: "", options: [.regularExpression, .caseInsensitive]
        )
        return (language.saysRepeatsOnce ? sayingRepeatsOnce(text) : text)
            .replacingOccurrences(of: #"\s+([,.?!])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #",?([.?!])\.+"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #",([.?!])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
    }

    private static func sayingRepeatsOnce(_ spoken: String) -> String {
        var text = spoken
        var previous = ""
        while previous != text {
            previous = text
            text = text.replacingOccurrences(of: repeats, with: "$1", options: [.regularExpression, .caseInsensitive])
        }
        return text
    }
}
