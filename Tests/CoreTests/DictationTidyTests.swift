import Foundation
import Testing
@testable import Core

@Suite("Dictation tidy")
struct DictationTidyTests {
    private func tidy(_ spoken: String, in language: String = "en-US") -> String {
        DictationTidy.tidy(spoken, heardIn: Locale(identifier: language))
    }

    @Test("fillers go, with the comma the recogniser put after them")
    func fillers() {
        #expect(tidy("Uh, so um I want, er, the tests to pass. Hmm.") == "So I want the tests to pass.")
    }

    @Test("a stuttered word or phrase is said once")
    func repeats() {
        #expect(tidy("fix the the login bug") == "Fix the login bug")
        #expect(tidy("I want to I want to fix it") == "I want to fix it")
        #expect(tidy("where, where the token expires") == "Where the token expires")
    }

    @Test("a filler next to a full stop or question mark leaves the sentence ending alone")
    func punctuation() {
        #expect(tidy("Open the file, um. Then run it.") == "Open the file. Then run it.")
        #expect(tidy("Is it done, uh?") == "Is it done?")
    }

    @Test("words that only contain a filler survive")
    func wordsContainingFillers() {
        #expect(tidy("rerun the umbrella error handler") == "Rerun the umbrella error handler")
        #expect(tidy("summer human") == "Summer human")
    }

    @Test("silence stays empty")
    func empty() {
        #expect(tidy("  um  ").isEmpty)
    }

    @Test("every English region loses the English fillers", arguments: ["en", "en-GB", "en_ZA"])
    func englishRegions(language: String) {
        #expect(tidy("um, open the uh file", in: language) == "Open the file")
    }

    @Test("Portuguese words that sound like fillers stay", arguments: ["pt-PT", "pt-BR", "pt_PT"])
    func portugueseWords(language: String) {
        for spoken in [
            "Cria um botão", "Um botão e uma lista", "Faz tipo um menu", "Ah, já percebi", "Tem 10 mm",
            "É uma maçã para o irmão", "Falta um.", "Tem 3 hm", "Falta um, um botão", "Vê se se pode fechar",
            "Diz-nos nos comentários"
        ] {
            #expect(tidy(spoken, in: language) == spoken)
        }
    }

    @Test("Portuguese loses the sounds that are not words", arguments: ["pt-PT", "pt-BR"])
    func portugueseFillers(language: String) {
        #expect(tidy("ãã, cria, hã, um botão, hum. Hmm, e uma lista", in: language) == "Cria um botão. e uma lista")
        #expect(tidy("Ããã abre ahn o ficheiro, hum?", in: language) == "Abre o ficheiro?")
    }

    @Test("each Portuguese sound goes", arguments: ["ãã", "ããã", "ããn", "ãh", "ãhn", "hã", "hãã", "hãn", "ahn", "ahm", "hum", "Hmm"])
    func portugueseSounds(sound: String) {
        #expect(tidy("abre \(sound) um ficheiro", in: "pt-PT") == "Abre um ficheiro")
    }

    @Test("each English sound goes", arguments: ["uh", "uhm", "um", "umm", "er", "erm", "ah", "hm", "Hmm", "mm"])
    func englishSounds(sound: String) {
        #expect(tidy("open \(sound) the file") == "Open the file")
    }

    @Test("a language without a list keeps everything that was said", arguments: ["fr-FR", "de-DE", "ja-JP"])
    func withoutList(language: String) {
        #expect(tidy(" um, vous vous levez, hum ? ", in: language) == "Um, vous vous levez, hum ?")
        #expect(tidy("Er kommt um acht", in: language) == "Er kommt um acht")
    }

    @Test("an unknown language keeps everything that was said")
    func unknownLanguage() {
        #expect(DictationTidy.tidy("um the the file", heardIn: nil) == "Um the the file")
    }
}
