import Foundation

public enum DictationInsertion {
    public struct Result: Equatable, Sendable {
        public var text: String
        public var caret: Int
        public var heardRange: NSRange
    }

    public static func writing(_ heard: String, into draft: String, replacing earlier: NSRange?, caret: Int) -> Result {
        let body = draft as NSString
        let whole = NSRange(location: 0, length: body.length)
        let spoken = earlier.map { NSIntersectionRange($0, whole) }
            ?? NSRange(location: min(max(caret, 0), body.length), length: 0)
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
