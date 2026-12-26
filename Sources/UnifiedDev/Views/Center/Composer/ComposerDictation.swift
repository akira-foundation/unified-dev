import Core
import SwiftUI

@MainActor
struct ComposerDictationTarget {
    var composer: String
    var text: Binding<String>
    var caret: Binding<Int>

    var draft: SlashCommandDraft { SlashCommandDraft.parse(text.wrappedValue) }

    func write(_ result: DictationInsertion.Result?) {
        guard let result else { return }
        var draft = draft
        draft.body = result.text
        text.wrappedValue = draft.text
        caret.wrappedValue = result.caret
    }
}

@MainActor
@Observable
final class ComposerDictation {
    let recorder = DictationRecorder()
    private var session: DictationSession?

    var provisionalRange: NSRange? { session?.provisionalRange }

    func toggle(into target: ComposerDictationTarget, hints: [String]) {
        let isStopping = recorder.isListening
        Task {
            if isStopping {
                guard let heard = await recorder.stop() else { return }
                finish(heard, into: target)
                return
            }
            guard recorder.isIdle, !recorder.endedByItself else { return }
            session = DictationSession(composer: target.composer)
            await recorder.start(hints: hints)
        }
    }

    func hear(_ transcript: String, into target: ComposerDictationTarget) {
        target.write(session?.hear(
            transcript, in: target.composer, draft: target.draft.body, caret: target.caret.wrappedValue
        ))
    }

    func finishByItself(into target: ComposerDictationTarget) {
        guard recorder.endedByItself else { return }
        finish(recorder.transcript, into: target)
        recorder.cancel()
    }

    func noteDraft(of target: ComposerDictationTarget) {
        session?.noteDraft(target.draft.body)
    }

    func settle(into target: ComposerDictationTarget) {
        hear(recorder.transcript, into: target)
        drop()
    }

    func drop() {
        recorder.cancel()
        session = nil
    }

    private func finish(_ transcript: String, into target: ComposerDictationTarget) {
        target.write(session?.finish(
            transcript, heardIn: recorder.locale, in: target.composer,
            draft: target.draft.body, caret: target.caret.wrappedValue
        ))
        session = nil
    }
}
