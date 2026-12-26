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
    }

    @Test("a word that needs a noun after it is a stutter when it is repeated", arguments: [
        ("open the, the file", "Open the file"), ("the the the file", "The file"), ("The the file", "The file"),
        ("Done. The the file", "Done. The file"), ("the um the file", "The file"), ("add a a button", "Add a button"),
        ("it needs an an icon", "It needs an icon"), ("open your your settings", "Open your settings"),
        ("look in the in the folder", "Look in the folder"), ("click on the, on the button", "Click on the button"),
        ("In the in the folder", "In the folder"), ("open the the the file", "Open the file"),
        ("read our our notes", "Read our notes"), ("close their their tabs", "Close their tabs"),
        ("keep its its name", "Keep its name"), ("Ready? The the file", "Ready? The file"),
        ("um take me back to the take me back to the top", "Take me back to the top")
    ])
    func stutters(spoken: String, written: String) {
        #expect(tidy(spoken) == written)
    }

    @Test("a phrase that needs a verb after it is a stutter when it is repeated", arguments: [
        ("I want to I want to I want to fix it", "I want to fix it"),
        ("I'm going to I'm going to fix it", "I'm going to fix it"),
        ("so we need to we need to fix it", "So we need to fix it"),
        ("um I'm trying to I'm trying to fix it", "I'm trying to fix it"),
        ("It works, but I’d like to I’d like to fix it", "It works, but I’d like to fix it"),
        ("Done! I would really like to I would really like to fix it", "Done! I would really like to fix it")
    ])
    func stutteredPhrases(spoken: String, written: String) {
        #expect(tidy(spoken) == written)
    }

    @Test("a repeat that is good English stays", arguments: [
        "It is very very slow", "He had had enough", "I know that that works", "What it is is a bug",
        "Log in in the morning", "Turn it on on Monday", "Give her her key", "The page it links to to check",
        "He tried again and again and then gave up", "It fails again and again and again", "Go step by step by step",
        "They went door to door to sell it", "We met face to face to face", "I want to want to learn",
        "No no no no", "Move plan A a week", "So did I I think", "If I need to, I need to ask", "The the.",
        "If I need to I need to ask", "The thing I need to I need to do today", "Add pizza a day"
    ])
    func repeatsOnPurpose(spoken: String) {
        #expect(tidy(spoken) == spoken)
    }

    @Test("a repeat that may be a stutter or may be meant is kept", arguments: [
        "Where, where the token expires", "I think I think it works", "Fix fix the bug", "I I want it"
    ])
    func unclearRepeats(spoken: String) {
        #expect(tidy(spoken) == spoken)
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
