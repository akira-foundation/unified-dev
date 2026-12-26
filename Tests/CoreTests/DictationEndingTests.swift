import Foundation
import Testing
@testable import Core

@Suite("Dictation ending")
struct DictationEndingTests {
    private func error(_ domain: String, _ code: Int, _ message: String = "Something broke") -> NSError {
        NSError(domain: domain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }

    @Test("a final result in the middle of a dictation ends it with nothing to report")
    func finalResult() {
        #expect(DictationEnding.of(isListening: true, error: nil) == .byItself(failure: nil))
    }

    @Test("an error in the middle of a dictation ends it and says what went wrong", arguments: [
        ("kAFAssistantErrorDomain", 1101), ("kLSRErrorDomain", 102), ("SFSpeechErrorDomain", 1),
        ("SFSpeechErrorDomain", 216), ("kLSRErrorDomain", 1110)
    ])
    func failure(domain: String, code: Int) {
        #expect(
            DictationEnding.of(isListening: true, error: error(domain, code, "The recogniser crashed"))
                == .byItself(failure: "Dictation stopped: The recogniser crashed")
        )
    }

    @Test("hearing nothing or being cancelled ends a dictation without an error", arguments: [
        ("kAFAssistantErrorDomain", 1110), ("kAFAssistantErrorDomain", 216), ("kLSRErrorDomain", 301)
    ])
    func ordinary(domain: String, code: Int) {
        #expect(DictationEnding.of(isListening: true, error: error(domain, code)) == .byItself(failure: nil))
    }

    @Test("whatever arrives once the microphone is off answers the stop and is never an error")
    func afterStop() {
        #expect(DictationEnding.of(isListening: false, error: nil) == .asked)
        #expect(DictationEnding.of(isListening: false, error: error("kAFAssistantErrorDomain", 1110)) == .asked)
        #expect(DictationEnding.of(isListening: false, error: error("SFSpeechErrorDomain", 1)) == .asked)
    }
}
