import Testing
@testable import Core

@Suite("Archiving a workspace once its merge is settled")
@MainActor
struct MergeArchiveSequenceTests {
    private final class Steps: MergeArchiveSteps {
        enum Step: Equatable {
            case look, objection, inFlight(String?), archive, stopWaiting, tell(MergeArchiveNews)
        }

        var record = WorkspacePullRequestRecord()
        var branch = "fix/1-own"
        var isEnabled = true
        var standing = OpenPullRequestStanding.clear
        var isBusy = false
        var textBefore: [String] = []
        var textAfter: [String] = []
        var objects: String?
        var flying: String?
        var outcome = WorkspaceArchiveOutcome.archived
        var isGone = false
        var isStillWaiting = true
        var openPullRequests: [Int] = []
        var hasArchiveScript = false
        var duringInFlight: (Steps) -> Void = { _ in }
        var duringArchive: (Steps) -> Void = { _ in }
        private(set) var taken: [Step] = []

        init(waiting: Bool = true) {
            if waiting { record.startWaiting(for: .init(number: 1, head: "abc", ownBranch: "fix/1-own")) }
        }

        func look() async -> MergeArchiveLook? {
            taken.append(.look)
            return isGone ? nil : MergeArchiveLook(
                record: record, workspaceBranch: branch, isEnabled: isEnabled, pullRequests: standing,
                isBusy: isBusy, unsavedFiles: textBefore
            )
        }

        func unsavedFiles() async -> [String] { textAfter }

        func objection() async -> String? {
            taken.append(.objection)
            return objects
        }

        func inFlight(mergedHead: String?) async -> String? {
            taken.append(.inFlight(mergedHead))
            duringInFlight(self)
            return flying
        }

        func archive() async -> WorkspaceArchiveOutcome {
            taken.append(.archive)
            duringArchive(self)
            return outcome
        }

        func stopWaiting() async { taken.append(.stopWaiting) }
        func tell(_ news: MergeArchiveNews) { taken.append(.tell(news)) }
    }

    private func steps(
        waiting: Bool = true, announces: Bool = true, _ change: (Steps) -> Void = { _ in }
    ) async -> [Steps.Step] {
        let steps = Steps(waiting: waiting)
        change(steps)
        await MergeArchiveSequence.run(steps, announces: announces)
        return steps.taken
    }

    private let everyCheck: [Steps.Step] = [.look, .objection, .inFlight("abc")]

    @Test("nothing holds it, so it is archived after every check, against the commit that merged")
    func goesAhead() async {
        #expect(await steps() == everyCheck + [.archive])
    }

    @Test("a workspace that waits for no merge, or is gone, is left alone")
    func nothingToDo() async {
        #expect(await steps(waiting: false) == [.look])
        #expect(await steps { $0.isGone = true } == [.look])
    }

    @Test("a setting turned off or a branch moved on ends the wait without a word")
    func endsTheWait() async {
        #expect(await steps { $0.isEnabled = false } == [.look, .stopWaiting])
        #expect(await steps { $0.branch = "fix/2-next" } == [.look, .stopWaiting])
    }

    @Test("an open pull request or running work holds it, said on the merge and not on every poll")
    func keepsWaiting() async {
        let held = OpenPullRequestStanding.open([2])
        #expect(await steps { $0.standing = held } == [.look, .tell(.held(held))])
        #expect(await steps(announces: false) { $0.standing = held } == [.look])
        #expect(await steps(announces: false) { $0.isBusy = true } == [.look])
    }

    @Test("text that is not saved holds it, and is told on a poll as well")
    func waitsForText() async {
        #expect(await steps(announces: false) { $0.textBefore = ["a.swift"] } == [
            .look, .tell(.unsavedText(["a.swift"])),
        ])
    }

    @Test("an objection ends the wait before anything else is asked")
    func objection() async {
        #expect(await steps(announces: false) { $0.objects = "2 messages are queued." } == [
            .look, .objection, .stopWaiting, .tell(.notArchived("2 messages are queued.")),
        ])
    }

    @Test("a wait that ended while the checks ran is not archived")
    func checksAgain() async {
        #expect(await steps { $0.duringInFlight = { $0.isStillWaiting = false } } == everyCheck)
        #expect(await steps {
            $0.duringInFlight = { $0.isStillWaiting = false }
            $0.flying = "1 commit is not pushed."
        } == everyCheck)
    }

    @Test("work still in flight stops it short of the archive and ends the wait")
    func inFlight() async {
        #expect(await steps(announces: false) { $0.flying = "1 commit is not pushed." } == everyCheck + [
            .stopWaiting, .tell(.notArchived("1 commit is not pushed.")),
        ])
    }

    @Test("a check that could not be made keeps the wait, and is told only on the merge")
    func couldNotCheck() async {
        let reason = MergeArchiveInFlight.unreadable
        #expect(await steps { $0.flying = reason } == everyCheck + [.tell(.notArchived(reason))])
        #expect(await steps(announces: false) { $0.flying = reason } == everyCheck)
    }

    @Test("a pull request that opened while it was being archived keeps the wait")
    func refusedByAPullRequest() async throws {
        let reason = try #require(OpenPullRequestStanding.open([3]).refusal)
        #expect(await steps(announces: false) {
            $0.outcome = .refused(reason)
            $0.duringArchive = { $0.openPullRequests = [3] }
        } == everyCheck + [.archive])
    }

    @Test("a refused archive ends the wait and says why")
    func refused() async {
        #expect(await steps(announces: false) { $0.outcome = .refused("uncommitted changes") } == everyCheck + [
            .archive, .stopWaiting, .tell(.notArchived("uncommitted changes")),
        ])
    }

    @Test("text typed during the archive keeps the wait, unless its script would run again")
    func textDuringTheArchive() async {
        func change(_ steps: Steps) {
            steps.outcome = .refused("text")
            steps.duringArchive = { $0.textAfter = ["a.swift"] }
        }
        #expect(await steps(announces: false, change) == everyCheck + [.archive, .tell(.unsavedText(["a.swift"]))])
        #expect(await steps(announces: false) {
            change($0)
            $0.hasArchiveScript = true
        } == everyCheck + [.archive, .stopWaiting, .tell(.notArchived("text"))])
    }
}
