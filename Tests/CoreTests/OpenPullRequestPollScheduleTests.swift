import Testing
import Foundation
@testable import Core

@Suite("When a project's open pull requests are read")
struct OpenPullRequestPollScheduleTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)
    private let one = RepoID("one")
    private let two = RepoID("two")

    private func row(_ repo: RepoID, worth: Bool = true, held: Bool = false) -> OpenPullRequestPollSchedule.Row {
        .init(repo: repo, isWorthAsking: worth, isHeld: held)
    }

    private func pullRequest(_ number: Int, _ state: String) -> PullRequest {
        PullRequest(number: number, title: "", url: "", state: state, branch: "a", closedAt: nil)
    }

    @Test("many workspaces of one project cost one read, and one project is read at a time")
    func oneReadPerProject() {
        var schedule = OpenPullRequestPollSchedule()
        let rows = [row(one), row(one), row(one, held: true), row(two)]
        let asked = (0..<4).map { _ in schedule.due(rows: rows, now: start) }
        #expect(asked == [one, two, nil, nil])
    }

    @Test("a project holding a workspace back is read more often than one that is not")
    func intervals() {
        var schedule = OpenPullRequestPollSchedule()
        let rows = [row(one, held: true), row(two)]
        _ = schedule.due(rows: rows, now: start)
        _ = schedule.due(rows: rows, now: start)
        let held = start.addingTimeInterval(OpenPullRequestPollSchedule.heldInterval)
        #expect(schedule.due(rows: rows, now: held.addingTimeInterval(-1)) == nil)
        #expect(schedule.due(rows: rows, now: held) == one)
        #expect(schedule.due(rows: rows, now: held) == nil)
        #expect(schedule.due(rows: rows, now: start.addingTimeInterval(OpenPullRequestPollSchedule.interval)) == two)
    }

    @Test("a project with nothing to ask about is never read")
    func nothingToAsk() {
        var schedule = OpenPullRequestPollSchedule()
        #expect(schedule.due(rows: [row(one, worth: false)], now: start) == nil)
    }

    @Test("a pull request that just merged or just opened is read at once, and only once")
    func newsHurries() {
        var schedule = OpenPullRequestPollSchedule()
        let rows = [row(one)]
        let id = WorkspaceID("w")
        _ = schedule.due(rows: rows, now: start)

        schedule.note(pullRequest(5, "OPEN"), of: id, in: one, open: [5])
        #expect(schedule.due(rows: rows, now: start) == nil)
        schedule.note(pullRequest(5, "MERGED"), of: id, in: one, open: [5])
        #expect(schedule.due(rows: rows, now: start) == one)
        schedule.note(pullRequest(5, "MERGED"), of: id, in: one, open: [5])
        #expect(schedule.due(rows: rows, now: start) == nil)
        schedule.note(pullRequest(6, "OPEN"), of: id, in: one, open: [])
        #expect(schedule.due(rows: rows, now: start) == one)
    }
}
