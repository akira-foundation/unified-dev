import Foundation
import Testing
@testable import Core

@Suite("PullRequestProvenanceWording")
struct PullRequestProvenanceWordingTests {
    private typealias Wording = PullRequestProvenanceWording

    @Test("only a seen pass is drawn green", arguments: [
        PullRequestProvenance.Outcome.failed,
        .unclear(.noResult), .unclear(.inBackground), .unclear(.cutShort), .unclear(.refused), .unclear(.exitHidden),
        .unclear(.failedPerhapsBeforeTheTests),
    ])
    func onlyPassIsPositive(_ outcome: PullRequestProvenance.Outcome) {
        #expect(Wording.tone(outcome) != .positive)
        #expect(Wording.outcome(outcome) != Wording.outcome(.passed))
        #expect(Wording.symbol(outcome) != Wording.symbol(.passed))
    }

    @Test("a pass reads as passed, in green")
    func passIsPositive() {
        #expect(Wording.tone(.passed) == .positive)
        #expect(Wording.outcome(.passed) == "Passed")
    }

    @Test("a run before the last commit is called stale")
    func staleWording() {
        #expect(Wording.isStale(.beforeLastCommit))
        #expect(Wording.freshness(.beforeLastCommit).contains("stale"))
        #expect(!Wording.isStale(.afterLastCommit))
        #expect(!Wording.isStale(.lastCommitUnknown))
    }

    @Test("one run says nothing about repeats, several say how many")
    func runCount() {
        #expect(Wording.runs(1) == nil)
        #expect(Wording.runs(3) == "Ran 3 times, the latest is shown")
    }

    @Test("a model nobody recorded is said to be missing rather than left blank")
    func missingModel() {
        let author = PullRequestProvenance.Author(
            agentKind: .grok, model: "", sessionID: SessionID("s"), chatTitle: "c", workspaceName: "w", at: Date()
        )
        #expect(Wording.model(author) == "Not recorded")
        #expect(Wording.agent(author) == AgentKind.grok.label)
    }
}
