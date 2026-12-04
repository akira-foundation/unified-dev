import Foundation
import Testing
@testable import Core

@Suite("The drafts every question card reads and writes")
struct AgentQuestionDraftsTests {
    private let publish = AgentQuestion(
        question: "Where should the notes go?",
        header: "Publish",
        options: [.init(label: "Publish now"), .init(label: "Hold as a draft")]
    )

    private let opening = AgentQuestionStep(count: 1, index: 0)

    @Test("a choice is still read back after many other cards were drawn and written")
    func choiceSurvivesDrawingOtherCards() {
        var drafts = AgentQuestionDrafts(limit: 4)
        drafts.change("live") { $0.choose("Hold as a draft", on: publish, at: opening) }

        for index in 0..<100 {
            _ = drafts.draft(for: "answered-\(index)")
            drafts.change("answered-\(index)") { _ in }
        }

        let read = drafts.draft(for: "live")
        #expect(read.chosen[publish.id] == ["Hold as a draft"])
        #expect(read.isComplete([publish]))
    }

    @Test("a choice taken back keeps the card on the question it was shown")
    func choiceTakenBackIsKept() {
        var drafts = AgentQuestionDrafts(limit: 2)
        drafts.change("live") { $0.choose("Publish now", on: publish, at: opening) }
        drafts.change("live") { $0.choose("Publish now", on: publish, at: opening) }

        for index in 0..<50 {
            drafts.change("other-\(index)") { _ in }
        }

        let read = drafts.draft(for: "live")
        #expect(read.walked == 0)
        #expect(!read.isComplete([publish]))
    }

    @Test("reading a draft changes nothing the drafts hold")
    func readingIsPure() {
        var drafts = AgentQuestionDrafts(limit: 2)
        drafts.change("live") { $0.choose("Publish now", on: publish, at: opening) }
        let before = drafts

        for index in 0..<10 { _ = drafts.draft(for: "drawn-\(index)") }

        #expect(drafts == before)
    }

    @Test("a question nobody has written on reads as an empty draft")
    func unwrittenIsEmpty() {
        let drafts = AgentQuestionDrafts(limit: 2)

        #expect(drafts.draft(for: "never") == AgentQuestionDraft())
        #expect(!drafts.draft(for: "never").isComplete([publish]))
    }

    @Test("a draft holding a choice is kept however many others are written after it")
    func chosenDraftIsKept() {
        var drafts = AgentQuestionDrafts(limit: 2)
        drafts.change("live") { $0.choose("Publish now", on: publish, at: opening) }

        for index in 0..<50 {
            drafts.change("other-\(index)") { _ in }
        }

        #expect(drafts.draft(for: "live").chosen[publish.id] == ["Publish now"])
    }

    @Test("a walked step with nothing chosen yet is kept, so the card does not jump back")
    func walkedStepIsKept() {
        var drafts = AgentQuestionDrafts(limit: 2)
        drafts.change("live") { $0.walked = 1 }

        for index in 0..<50 {
            drafts.change("other-\(index)") { _ in }
        }

        #expect(drafts.draft(for: "live").walked == 1)
    }

    @Test("an opened Other row with nothing typed yet is kept")
    func openedOtherIsKept() {
        var drafts = AgentQuestionDrafts(limit: 2)
        drafts.change("live") { $0.writeOther(on: publish) }

        for index in 0..<50 {
            drafts.change("other-\(index)") { _ in }
        }

        #expect(drafts.draft(for: "live").isWritingOther.contains(publish.id))
    }

    @Test("drafts left untouched are let go of, so the count stays at the limit")
    func untouchedDraftsAreLetGo() {
        var drafts = AgentQuestionDrafts(limit: 3)

        for index in 0..<50 {
            drafts.change("other-\(index)") { _ in }
        }

        #expect(drafts.count == 3)
    }
}
