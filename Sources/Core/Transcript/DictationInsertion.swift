import Foundation

public enum DictationInsertion {
    public struct Result: Equatable, Sendable {
        public var text: String
        public var caret: Int
        public var heardRange: NSRange
    }

    public static func writing(_ heard: String, into draft: String, replacing earlier: NSRange?, caret: Int) -> Result {
        let body = draft as NSString
        let start = min(max(earlier?.location ?? caret, 0), body.length)
        let spoken = NSRange(location: start, length: min(earlier?.length ?? 0, body.length - start))
        let remaining = body.replacingCharacters(in: spoken, with: "")
        let insertion = QuickPromptInsertion.inserting(heard, into: remaining, at: spoken.location)
        let written = (heard.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).length
        return Result(
            text: insertion.text,
            caret: insertion.caret,
            heardRange: NSRange(location: insertion.caret - written, length: written)
        )
    }
}
