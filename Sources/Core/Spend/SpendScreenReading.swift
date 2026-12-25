import Foundation

public enum SpendScreenReading {
    public static func complaints(
        about text: String, expecting sentence: String?, naming accounts: [String]
    ) -> [String] {
        let whole = RecognisedText.comparable(text)
        guard let heading = whole.range(of: RecognisedText.comparable(SpendLines.byAccount), options: .backwards) else {
            return ["the screen has no \"\(SpendLines.byAccount)\" section"]
        }
        let seen = whole[heading.upperBound...]
        var found: [String] = []
        if sentence == nil, accounts.isEmpty {
            found.append("there is no sentence and no account to look for")
        }
        if let sentence, !seen.contains(RecognisedText.comparable(sentence)) {
            found.append("the screen does not say \"\(sentence)\"")
        }
        for other in [SpendLines.accountsNotRead, SpendLines.accountsFailed]
        where other != sentence && seen.contains(RecognisedText.comparable(other)) {
            found.append("the screen says \"\(other)\"")
        }
        for account in accounts where !seen.contains(RecognisedText.comparable(account)) {
            found.append("the screen does not name \(account)")
        }
        return found
    }
}
