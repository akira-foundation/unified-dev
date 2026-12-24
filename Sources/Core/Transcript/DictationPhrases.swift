public struct DictationPhrases: Sendable {
    public private(set) var transcript = ""
    private var spokenBefore = ""
    private var lastPhrase = ""
    private var isPhraseOpen = false

    public init() {}

    public mutating func hear(_ text: String, endsPhrase: Bool, isFinal: Bool) {
        let repeatsLastPhrase = !isPhraseOpen && text == lastPhrase
        if !repeatsLastPhrase {
            isPhraseOpen = true
            transcript = spokenBefore.isEmpty ? text : spokenBefore + " " + text
        }
        if endsPhrase || isFinal, isPhraseOpen {
            spokenBefore = transcript
            lastPhrase = text
            isPhraseOpen = false
        }
    }
}
