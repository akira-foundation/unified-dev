import Testing
@testable import Core

@Suite("Dictation tidy")
struct DictationTidyTests {
    @Test("fillers go, with the comma the recogniser put after them")
    func fillers() {
        #expect(DictationTidy.tidy("Uh, so um I want, er, the tests to pass. Hmm.") == "So I want the tests to pass.")
    }

    @Test("a stuttered word or phrase is said once")
    func repeats() {
        #expect(DictationTidy.tidy("fix the the login bug") == "Fix the login bug")
        #expect(DictationTidy.tidy("I want to I want to fix it") == "I want to fix it")
        #expect(DictationTidy.tidy("where, where the token expires") == "Where the token expires")
    }

    @Test("a filler next to a full stop or question mark leaves the sentence ending alone")
    func punctuation() {
        #expect(DictationTidy.tidy("Open the file, um. Then run it.") == "Open the file. Then run it.")
        #expect(DictationTidy.tidy("Is it done, uh?") == "Is it done?")
    }

    @Test("words that only contain a filler survive")
    func wordsContainingFillers() {
        #expect(DictationTidy.tidy("rerun the umbrella error handler") == "Rerun the umbrella error handler")
        #expect(DictationTidy.tidy("summer human") == "Summer human")
    }

    @Test("silence stays empty")
    func empty() {
        #expect(DictationTidy.tidy("  um  ").isEmpty)
    }
}
