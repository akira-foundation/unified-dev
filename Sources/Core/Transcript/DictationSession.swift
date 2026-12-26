import Foundation

public struct DictationSession: Equatable, Sendable {
    public private(set) var provisionalRange: NSRange?

    private let composer: String
    private var latestTranscript = ""
    private var settledTranscript = ""
    private var writtenDraft = ""
    private var writtenCaret = 0

    public init(composer: String) {
        self.composer = composer
    }

    public mutating func noteDraft(_ draft: String) {
        guard let provisionalRange, draft != writtenDraft else { return }
        if provisionalRange.length > 0 { settledTranscript = latestTranscript }
        self.provisionalRange = nil
    }

    public mutating func hear(
        _ transcript: String, in composer: String, draft: String, caret: Int
    ) -> DictationInsertion.Result? {
        guard composer == self.composer, !transcript.isEmpty else { return nil }
        noteDraft(draft)
        latestTranscript = transcript
        return write(unsettled(in: transcript), into: draft, caret: caret)
    }

    public mutating func finish(
        _ transcript: String, heardIn locale: Locale?, in composer: String, draft: String, caret: Int
    ) -> DictationInsertion.Result? {
        guard composer == self.composer else { return nil }
        noteDraft(draft)
        defer { provisionalRange = nil }
        guard !transcript.isEmpty else { return nil }
        let tidied = DictationTidy.tidy(
            unsettled(in: transcript), heardIn: locale, opensSentence: settledTranscript.isEmpty
        )
        return write(tidied, into: draft, caret: caret)
    }

    private func unsettled(in transcript: String) -> String {
        DictationContinuation.text(in: transcript, after: settledTranscript)
    }

    private mutating func write(_ words: String, into draft: String, caret: Int) -> DictationInsertion.Result? {
        guard provisionalRange != nil || !words.isEmpty else { return nil }
        var result = DictationInsertion.writing(words, into: draft, replacing: provisionalRange, caret: caret)
        if let provisionalRange, caret != writtenCaret {
            let growth = (result.text as NSString).length - (draft as NSString).length
            result.caret = Self.caret(caret, after: provisionalRange, became: result.heardRange, growth: growth)
        }
        provisionalRange = result.heardRange
        writtenDraft = result.text
        writtenCaret = result.caret
        return result
    }

    private static func caret(_ caret: Int, after earlier: NSRange, became heard: NSRange, growth: Int) -> Int {
        if caret <= earlier.location { return caret }
        if caret >= earlier.upperBound { return caret + growth }
        return min(caret, heard.upperBound)
    }
}
