import Foundation

public enum DictationTidy {
    private struct Language {
        var fillers: String
        var stutters: [String] = []
    }

    private static let languages = [
        "en": Language(fillers: #"u+h+m*|u+m+|e+r+m*|a+h+|h+m+|m{2,}"#, stutters: englishStutters),
        "pt": Language(fillers: #"ã{2,}h*n*|ã+h+n*|h+ã+n*|a+h+[nm]+|h+u+m+|h+m{2,}"#)
    ]

    private static let englishStutters: [String] = {
        let word = #"[\w'’]+\s+"#
        let beforeNoun = "((?:\(word)){0,4}(?:the|a|an|your|our|their|its)),?"
        let beforeVerb = "((?:\(word)){1,3}(?:want|need|going|trying|like)\\s+to)"
        let sentenceStart = #"(?i)(?:^\s*|(?<=[.?!]\s))"#
        let midSentence = #"(?<![\w'’/.-])"#
        let clauseStart = #"(?<=\b(?:[Ss]o|[Bb]ut)\s)"#
        return [
            sentenceStart + beforeNoun, midSentence + beforeNoun,
            sentenceStart + beforeVerb, clauseStart + beforeVerb
        ].map { $0 + #"\s+\1(?=\s+\w)"# }
    }()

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
        return saying(language.stutters, onceIn: text)
            .replacingOccurrences(of: #"\s+([,.?!])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #",?([.?!])\.+"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #",([.?!])"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
    }

    private static func saying(_ stutters: [String], onceIn spoken: String) -> String {
        var text = spoken
        var previous = ""
        while previous != text {
            previous = text
            for stutter in stutters {
                text = text.replacingOccurrences(of: stutter, with: "$1", options: .regularExpression)
            }
        }
        return text
    }
}
