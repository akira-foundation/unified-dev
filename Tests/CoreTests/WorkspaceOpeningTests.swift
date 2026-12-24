import Testing
@testable import Core

@MainActor
@Suite("Opening a workspace while its setup is approved", .timeLimit(.minutes(1)))
struct WorkspaceOpeningTests {
    @Test("approved while the project is still being read, setup runs once and then the agent starts")
    func approvedBeforeTheLaunch() async {
        let run = OpeningRun()
        run.begin(holding: .prepare)
        await run.reaches(.prepare)

        run.approve(holdingSetup: true)
        await run.reaches(.approvedSetup)
        run.release(.prepare)
        await run.reaches(.prepared)
        run.release(.approvedSetup)
        await run.reaches(.finish)

        #expect(run.log == ["approved setup started", "approved setup ended", "launched", "finished in pane"])
    }

    @Test("approved while the launch is being prepared, the launch is not cancelled")
    func approvedDuringTheLaunch() async {
        let run = OpeningRun()
        run.begin(holding: .launch)
        await run.reaches(.launch)

        run.approve()
        await run.reaches(.approvedSetup)
        run.release(.launch)
        await run.reaches(.finish)

        #expect(run.log == [
            "setup", "approved setup started", "approved setup ended", "launched", "finished in pane",
        ])
    }

    @Test("approved after the launch, the agent is not started a second time")
    func approvedAfterTheLaunch() async {
        let run = OpeningRun()
        run.begin()
        await run.reaches(.finish)

        run.approve()
        await run.reaches(.approvedSetupEnd)

        #expect(run.log == [
            "setup", "launched", "finished in pane", "approved setup started", "approved setup ended",
        ])
    }

    @Test("closing the workspace cancels the launch and the approved setup, and still finishes")
    func closingCancelsBoth() async {
        let run = OpeningRun()
        run.begin(holding: .launch)
        await run.reaches(.launch)
        run.approve(holdingSetup: true)
        await run.reaches(.approvedSetup)

        run.opening.cancel()
        run.release(.launch)
        run.release(.approvedSetup)
        await run.reaches(.finish)
        await run.reaches(.approvedSetupEnd)

        #expect(run.log.contains("launch cancelled") && run.log.contains("approved setup cancelled"))
        #expect(!run.log.contains("launched"))
    }

    @Test("closing the workspace while the launch waits for an approved setup does not launch")
    func closingWhileWaiting() async {
        let run = OpeningRun()
        run.begin(holding: .prepare)
        await run.reaches(.prepare)
        run.approve(holdingSetup: true)
        await run.reaches(.approvedSetup)
        run.release(.prepare)
        await run.reaches(.prepared)

        run.opening.cancel()
        run.release(.approvedSetup)
        await run.reaches(.finish)

        #expect(run.log == ["approved setup started", "approved setup cancelled", "finished without a pane"])
    }

    @Test("opening again gives up the first launch, so one agent starts")
    func openingTwice() async {
        let run = OpeningRun()
        run.begin(holding: .prepare)
        await run.reaches(.prepare)

        run.begin()
        await run.reaches(.finish)
        run.release(.prepare)
        await run.reaches(.finish)

        #expect(run.log == ["setup", "launched", "finished in pane", "finished without a pane"])
    }

    @Test("closing the workspace before the launch does not launch")
    func closingBeforeTheLaunch() async {
        let run = OpeningRun()
        run.begin(holding: .prepare)
        await run.reaches(.prepare)

        run.opening.cancel()
        run.release(.prepare)
        await run.reaches(.finish)

        #expect(run.log == ["finished without a pane"])
    }
}

@MainActor
private final class OpeningRun {
    enum Point: Hashable { case prepare, prepared, launch, finish, approvedSetup, approvedSetupEnd }

    let opening = WorkspaceOpening()
    private(set) var log: [String] = []
    private var state = SetupState.pending
    private var signals: [Point: AsyncStream<Void>.Continuation] = [:]
    private var arrivals: [Point: AsyncStream<Void>] = [:]
    private var held: [Point: CheckedContinuation<Void, Never>] = [:]

    init() {
        for point in [Point.prepare, .prepared, .launch, .finish, .approvedSetup, .approvedSetupEnd] {
            let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
            arrivals[point] = stream
            signals[point] = continuation
        }
    }

    func begin(holding point: Point? = nil) {
        opening.begin(
            prepare: { [self] in
                await arrive(at: .prepare, holding: point == .prepare)
                signals[.prepared]?.yield()
            },
            setup: { [self] _ in
                guard state.runsAsTheWorkspaceOpens(hasScript: true, hasSubmodules: false) else { return }
                log.append("setup")
                state = .succeeded
            },
            launch: { [self] in
                await arrive(at: .launch, holding: point == .launch)
                log.append(Task.isCancelled ? "launch cancelled" : "launched")
                return Task.isCancelled ? nil : "pane"
            },
            finish: { [self] pane in
                log.append(pane.map { "finished in \($0)" } ?? "finished without a pane")
                signals[.finish]?.yield()
            }
        )
    }

    func approve(holdingSetup holds: Bool = false) {
        opening.runApproved { [self] in
            log.append("approved setup started")
            if !holds { log.append("approved setup ended") }
            await arrive(at: .approvedSetup, holding: holds)
            if holds { log.append(Task.isCancelled ? "approved setup cancelled" : "approved setup ended") }
            state = .succeeded
            signals[.approvedSetupEnd]?.yield()
        }
    }

    func reaches(_ point: Point) async {
        guard let stream = arrivals[point] else { return }
        for await _ in stream { return }
    }

    func release(_ point: Point) {
        held.removeValue(forKey: point)?.resume()
    }

    private func arrive(at point: Point, holding: Bool) async {
        guard holding else {
            signals[point]?.yield()
            return
        }
        await withCheckedContinuation { continuation in
            held[point] = continuation
            signals[point]?.yield()
        }
    }
}
