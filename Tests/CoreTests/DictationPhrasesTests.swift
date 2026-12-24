import Testing
@testable import Core

@Suite("Dictation phrases")
struct DictationPhrasesTests {
    @Test("a phrase revised as it is heard keeps only its latest reading")
    func revisions() {
        var phrases = DictationPhrases()
        phrases.hear("Is this", endsPhrase: false, isFinal: false)
        phrases.hear("Is this working", endsPhrase: false, isFinal: false)
        #expect(phrases.transcript == "Is this working")
    }

    @Test("a phrase after a pause follows the one before instead of replacing it")
    func pauses() {
        var phrases = DictationPhrases()
        phrases.hear("Is this working?", endsPhrase: false, isFinal: false)
        phrases.hear("Is this working?", endsPhrase: true, isFinal: false)
        phrases.hear("Yes", endsPhrase: false, isFinal: false)
        phrases.hear("Yes, it is", endsPhrase: false, isFinal: false)
        #expect(phrases.transcript == "Is this working? Yes, it is")
    }

    @Test("the final result repeating the phrase already kept is not written twice")
    func finalRepeat() {
        var phrases = DictationPhrases()
        phrases.hear("Fix the login bug", endsPhrase: true, isFinal: false)
        phrases.hear("Fix the login bug", endsPhrase: true, isFinal: true)
        #expect(phrases.transcript == "Fix the login bug")
    }

    @Test("the final result of an open phrase is kept")
    func finalOpenPhrase() {
        var phrases = DictationPhrases()
        phrases.hear("Hello", endsPhrase: true, isFinal: false)
        phrases.hear("Thinking", endsPhrase: false, isFinal: false)
        phrases.hear("Thinking", endsPhrase: false, isFinal: true)
        #expect(phrases.transcript == "Hello Thinking")
    }
}
