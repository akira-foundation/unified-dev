import Foundation
import Testing
@testable import Core

private struct Desk {
    var session = DictationSession(composer: "chat")
    var locale = Locale(identifier: "en-US")
    var draft = ""
    var caret = 0

    init(draft: String = "", caret: Int? = nil) {
        self.draft = draft
        self.caret = caret ?? (draft as NSString).length
    }

    var shaded: String? {
        session.provisionalRange.map { (draft as NSString).substring(with: $0) }
    }

    mutating func hear(_ transcript: String, in composer: String = "chat") {
        take(session.hear(transcript, in: composer, draft: draft, caret: caret))
    }

    mutating func finish(_ transcript: String, in composer: String = "chat") {
        take(session.finish(transcript, heardIn: locale, in: composer, draft: draft, caret: caret))
    }

    mutating func edit(_ old: String, to new: String) {
        let range = (draft as NSString).range(of: old)
        draft = (draft as NSString).replacingCharacters(in: range, with: new)
        caret = range.location + (new as NSString).length
        session.noteDraft(draft)
    }

    mutating func type(_ typed: String, at offset: Int) {
        draft = (draft as NSString).replacingCharacters(in: NSRange(location: offset, length: 0), with: typed)
        caret = offset + (typed as NSString).length
        session.noteDraft(draft)
    }

    private mutating func take(_ result: DictationInsertion.Result?) {
        guard let result else { return }
        draft = result.text
        caret = result.caret
        session.noteDraft(draft)
    }
}

@Suite("Dictation session")
struct DictationSessionTests {
    @Test("an untouched dictation is rewritten in place and tidied at the end")
    func untouched() {
        var desk = Desk(draft: "Please now", caret: 6)
        desk.hear("fix")
        desk.hear("fix the um bug")
        #expect(desk.draft == "Please fix the um bug now")
        #expect(desk.shaded == "fix the um bug")
        desk.finish("fix the um bug")
        #expect(desk.draft == "Please Fix the bug now")
        #expect(desk.session.provisionalRange == nil)
    }

    @Test("the hesitations removed at the end are those of the language that was heard")
    func heardInPortuguese() {
        var desk = Desk()
        desk.locale = Locale(identifier: "pt-PT")
        desk.hear("cria hã um botão")
        desk.finish("cria hã um botão")
        #expect(desk.draft == "Cria um botão")
    }

    @Test("deleting mid-dictation and speaking again does not restore the deleted text")
    func deletingInTheMiddle() {
        var desk = Desk()
        desk.hear("Fix the login bug")
        desk.edit("login ", to: "")
        #expect(desk.session.provisionalRange == nil)
        desk.hear("Fix the login bug now")
        #expect(desk.draft == "Fix the now bug")
        #expect(desk.shaded == "now")
        desk.hear("Fix the login bug now please")
        #expect(desk.draft == "Fix the now please bug")
    }

    @Test("deleting everything leaves only what is said afterwards")
    func deletingEverything() {
        var desk = Desk()
        desk.hear("Fix the login bug")
        desk.edit("Fix the login bug", to: "")
        desk.hear("Fix the login bug")
        #expect(desk.draft.isEmpty)
        desk.hear("Fix the login bug. Open the file")
        #expect(desk.draft == "Open the file")
    }

    @Test("typing inside the dictated words keeps what was typed")
    func typingInTheMiddle() {
        var desk = Desk()
        desk.hear("Fix the bug")
        desk.type("ugly ", at: 8)
        desk.caret = (desk.draft as NSString).length
        desk.hear("Fix the bug today")
        #expect(desk.draft == "Fix the ugly bug today")
        desk.finish("Fix the bug today, um, please")
        #expect(desk.draft == "Fix the ugly bug today please")
    }

    @Test("an edit before the dictated words does not shift what is written next")
    func editingBefore() {
        var desk = Desk(draft: "Hello there.")
        desk.hear("fix it")
        desk.edit("Hello there", to: "Hi")
        desk.caret = (desk.draft as NSString).length
        desk.hear("fix it now")
        #expect(desk.draft == "Hi. fix it now")
        #expect(desk.shaded == "now")
    }

    @Test("pasted text stays, and speech goes on after it")
    func pasting() {
        var desk = Desk()
        desk.hear("Look at")
        desk.type(" https://example.com/a?b=c", at: 7)
        desk.hear("Look at and explain it")
        #expect(desk.draft == "Look at https://example.com/a?b=c and explain it")
    }

    @Test("undoing a deletion brings the words back once")
    func undoing() {
        var desk = Desk()
        desk.hear("Fix the login bug")
        desk.edit("login ", to: "")
        desk.edit("the bug", to: "the login bug")
        desk.hear("Fix the login bug now")
        #expect(desk.draft == "Fix the login bug now")
        #expect(desk.shaded == "now")
    }

    @Test("a reading corrected backwards does not reopen the words already closed")
    func correctedBackwards() {
        var desk = Desk()
        desk.hear("I scream for the log in page")
        desk.edit("I scream for ", to: "")
        desk.caret = (desk.draft as NSString).length
        desk.hear("Ice cream for the login page, and the footer")
        #expect(desk.draft == "the log in page and the footer")
    }

    @Test("a reading that shrinks past the closed words and grows again brings none of them back")
    func shrinksAndGrows() {
        var desk = Desk()
        desk.hear("one two three")
        desk.edit(" three", to: "")
        desk.hear("one two")
        desk.type("!", at: 7)
        desk.hear("one two three four")
        #expect(desk.draft == "one two! four")
    }

    @Test("several edits in a row each close what was heard by then")
    func severalEdits() {
        var desk = Desk()
        desk.hear("one two")
        desk.edit("one ", to: "")
        desk.caret = (desk.draft as NSString).length
        desk.hear("one two three four")
        desk.edit("three ", to: "")
        desk.edit("two", to: "2")
        desk.caret = (desk.draft as NSString).length
        desk.hear("one two three four five")
        #expect(desk.draft == "2 four five")
        #expect(desk.shaded == "five")
    }

    @Test("words retyped by hand exactly as they were heard are not replaced")
    func retypedByHand() {
        var desk = Desk()
        desk.hear("fix the bug")
        desk.edit("bug", to: "")
        desk.type("bug", at: 8)
        desk.hear("fix the bag now")
        #expect(desk.draft == "fix the bug now")
    }

    @Test("emoji and accents around the dictated words keep every range whole")
    func emojiAndAccents() {
        var desk = Desk(draft: "👩‍👩‍👧 Olá,")
        desk.hear("não é a sessão")
        #expect(desk.shaded == "não é a sessão")
        desk.edit("👩‍👩‍👧 ", to: "🇨🇻🎉 ")
        desk.edit("é a ", to: "")
        desk.caret = (desk.draft as NSString).length
        desk.hear("Não é a sessão à tarde")
        #expect(desk.draft == "🇨🇻🎉 Olá, não sessão à tarde")
        #expect(desk.shaded == "à tarde")
    }

    @Test("a language written without spaces goes on after the closed words")
    func withoutSpaces() {
        var desk = Desk()
        desk.hear("今日は")
        desk.edit("今日は", to: "")
        desk.hear("今日は天気がいい")
        #expect(desk.draft == "天気がいい")
    }

    @Test("an edit nobody reported is still found when the next words arrive")
    func unreportedEdit() {
        var hearing = Desk()
        hearing.hear("Fix the login bug")
        hearing.draft = "Fix the bug"
        hearing.caret = 8
        var finishing = hearing
        hearing.hear("Fix the login bug now")
        finishing.finish("Fix the login bug now")
        #expect(hearing.draft == "Fix the now bug")
        #expect(finishing.draft == "Fix the now bug")
    }

    @Test("a silent reading while listening keeps the words already written")
    func silentReading() {
        var desk = Desk()
        desk.hear("there")
        desk.hear("")
        #expect(desk.draft == "there")
        #expect(desk.shaded == "there")
    }

    @Test("a tail revised down to nothing at the end of the draft grows back in place")
    func emptiedTail() {
        var desk = Desk()
        desk.hear("one two three")
        desk.edit(" three", to: "")
        desk.hear("one two three four")
        desk.hear("one two")
        #expect(desk.draft.trimmingCharacters(in: .whitespaces) == "one two")
        desk.hear("one two three four five")
        #expect(desk.draft.hasPrefix("one two"))
        #expect(desk.draft.hasSuffix("four five"))
        desk.hear("one two")
        desk.type("!", at: 7)
        desk.caret = (desk.draft as NSString).length
        desk.hear("one two three four")
        #expect(desk.draft.hasPrefix("one two!"))
        #expect(!desk.draft.contains("three"))
    }

    @Test("a closed word split in two, or two joined into one, is still closed")
    func splitAndJoined() {
        var split = Desk()
        split.hear("fix the login page")
        split.edit("fix ", to: "")
        split.caret = (split.draft as NSString).length
        split.hear("fix the log in page now")
        #expect(split.draft == "the login page now")

        var joined = Desk()
        joined.hear("open the log in")
        joined.edit("open ", to: "")
        joined.caret = (joined.draft as NSString).length
        joined.hear("open the login now")
        #expect(joined.draft == "the log in now")
    }

    @Test("a word added before the last closed one does not repeat it")
    func addedWord() {
        var desk = Desk()
        desk.hear("go to store")
        desk.edit("go", to: "Go")
        desk.caret = (desk.draft as NSString).length
        desk.hear("go to the store and back")
        #expect(desk.draft == "Go to store and back")
    }

    @Test("an accent the recogniser adds later is the same word")
    func accentAddedLater() {
        var desk = Desk()
        desk.hear("um sessao")
        desk.edit("um ", to: "")
        desk.caret = (desk.draft as NSString).length
        desk.hear("sessão agora")
        #expect(desk.draft == "sessao agora")
    }

    @Test("symbols and quotes heard after an edit are kept")
    func symbolsAndQuotes() {
        var quoted = Desk()
        quoted.hear("say")
        quoted.edit("say", to: "Say")
        quoted.hear("say \"hello\"")
        #expect(quoted.draft == "Say \"hello\"")

        var sum = Desk()
        sum.hear("one")
        sum.edit("one", to: "1")
        sum.hear("one + two")
        #expect(sum.draft == "1 + two")
    }

    @Test("a caret inside words that shrink stays within them, and one after them moves by UTF-16 length")
    func caretFollowsLength() {
        var shrinking = Desk()
        shrinking.hear("one two three")
        shrinking.caret = 10
        shrinking.hear("one")
        #expect(shrinking.caret == 3)

        var growing = Desk(draft: "Olá  fim", caret: 4)
        growing.hear("sim")
        growing.caret = (growing.draft as NSString).length
        growing.hear("sim 🎉")
        #expect(growing.caret == (growing.draft as NSString).length)
    }

    @Test("a caret moved by hand stays where it was put")
    func movedCaret() {
        var desk = Desk(draft: "Hello  bye", caret: 6)
        desk.hear("one")
        desk.caret = 2
        desk.hear("one two")
        #expect(desk.caret == 2)
        desk.caret = (desk.draft as NSString).length
        desk.hear("one two three")
        #expect(desk.caret == (desk.draft as NSString).length)
        desk.caret = 8
        desk.hear("one two three four")
        #expect(desk.caret == 8)
        #expect(desk.draft == "Hello one two three four bye")
    }

    @Test("nothing heard for one composer is written in another")
    func anotherComposer() {
        var desk = Desk()
        desk.hear("Fix the login bug")
        desk.draft = "Another draft"
        desk.hear("Fix the login bug now", in: "other")
        desk.finish("Fix the login bug now", in: "other")
        #expect(desk.draft == "Another draft")
    }

    @Test("a dictation that ends with nothing heard leaves the draft alone")
    func endsInSilence() {
        var desk = Desk(draft: "Hello")
        desk.finish("")
        #expect(desk.draft == "Hello")
        desk.hear("there")
        desk.finish("")
        #expect(desk.draft == "Hello there")
        #expect(desk.session.provisionalRange == nil)
    }
}
