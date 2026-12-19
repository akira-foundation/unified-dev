import Testing
import Foundation
import Synchronization
@testable import Core

private final class SettableClock: Sendable {
    private let value: Mutex<Date>

    init(_ date: Date) { value = Mutex(date) }

    func set(_ date: Date) { value.withLock { $0 = date } }

    func read() -> Date { value.withLock { $0 } }
}

private final class ReadLog: Sendable {
    private let entries = Mutex<[(span: SpendSpan, now: Date)]>([])

    func note(_ span: SpendSpan, _ now: Date) { entries.withLock { $0.append((span, now)) } }

    var spans: [SpendSpan] { entries.withLock { $0.map(\.span) } }

    var instants: [Date] { entries.withLock { $0.map(\.now) } }
}

private actor Gate {
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    func pass() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

private let line = SpendAccountLine(
    accountID: AgentAccountID("work"), name: "Work", provider: .claudeCode, spend: Spend(), sessions: []
)

private let launch = Date(timeIntervalSince1970: 1_791_000_000)
private let lateEvening = Date(timeIntervalSince1970: 1_791_763_140)
private let pastMidnight = lateEvening.addingTimeInterval(120)

@MainActor
@Suite("Spend accounts model")
struct SpendAccountsModelTests {
    private let clock = SettableClock(launch)
    private let log = ReadLog()

    private func model() -> SpendAccountsModel {
        let clock = clock
        let model = SpendAccountsModel { clock.read() }
        clock.set(lateEvening)
        return model
    }

    private func reader(_ state: SpendAccountsState) -> SpendAccountsModel.Reader {
        let log = log
        return { span, now in
            log.note(span, now)
            return state
        }
    }

    @Test func showingReadsTheAccountsAtTheInstantTheScreenIsDrawnAt() async {
        let accounts = model()
        let viewer = SpendViewerID()

        await accounts.show(viewer, span: .week, read: reader(.read([line])))?.value

        #expect(accounts.state == .read([line]))
        #expect(log.instants == [lateEvening])
        #expect(accounts.now(for: viewer) == lateEvening)
    }

    @Test func anOldScreenLeavingAfterTheNewOneArrivedLeavesTheNewOneLoaded() async {
        let accounts = model()
        let old = SpendViewerID()
        let new = SpendViewerID()
        await accounts.show(old, span: .week, read: reader(.read([line])))?.value

        let arriving = accounts.show(new, span: .week, read: reader(.read([line])))
        accounts.hide(old)
        await arriving?.value

        #expect(accounts.state == .read([line]))
        #expect(accounts.state.status == nil)
        let reloaded = accounts.reload(read: reader(.read([])))
        await reloaded?.value
        #expect(reloaded != nil)
        #expect(accounts.state == .read([]))
    }

    @Test func theScreenThatOwnsTheStateLeavingUnloadsItAndStopsTheReloads() async {
        let accounts = model()
        let viewer = SpendViewerID()
        await accounts.show(viewer, span: .week, read: reader(.read([line])))?.value

        accounts.hide(viewer)

        #expect(accounts.state == .notRead)
        #expect(accounts.reload(read: reader(.read([line]))) == nil)
        #expect(log.spans == [.week])
    }

    @Test func aSlowReadForAnEarlierSpanDoesNotOverwriteTheLaterOne() async {
        let accounts = model()
        let viewer = SpendViewerID()
        let gate = Gate()
        let slow = accounts.show(viewer, span: .week) { _, _ in
            await gate.pass()
            return .failed
        }

        await accounts.show(viewer, span: .month, read: reader(.read([line])))?.value
        await gate.open()
        await slow?.value

        #expect(accounts.state == .read([line]))
    }

    @Test func aReloadAfterMidnightMovesTheHeaderAndTheAccountLinesTogether() async {
        let accounts = model()
        let viewer = SpendViewerID()
        await accounts.show(viewer, span: .today, read: reader(.read([line])))?.value
        clock.set(pastMidnight)
        let gate = Gate()
        let log = log

        let reloading = accounts.reload { span, now in
            await gate.pass()
            log.note(span, now)
            return .read([])
        }
        await Task.yield()
        #expect(accounts.now(for: viewer) == lateEvening)
        #expect(accounts.state == .read([line]))
        await gate.open()
        await reloading?.value

        #expect(accounts.now(for: viewer) == pastMidnight)
        #expect(accounts.state == .read([]))
        #expect(log.instants == [lateEvening, pastMidnight])
        #expect(log.spans == [.today, .today])
    }

    @Test func aScreenThatOwnsNothingIsDrawnAtTheLiveClock() async {
        let accounts = model()
        await accounts.show(SpendViewerID(), span: .week, read: reader(.read([line])))?.value
        clock.set(pastMidnight)

        #expect(accounts.now(for: SpendViewerID()) == pastMidnight)
    }

    @Test func aScreenThatShowsNothingYetIsStampedBeforeItsReadLands() async {
        let accounts = model()
        let viewer = SpendViewerID()
        let gate = Gate()

        let reading = accounts.show(viewer, span: .week) { _, _ in
            await gate.pass()
            return .read([line])
        }

        #expect(accounts.now(for: viewer) == lateEvening)
        await gate.open()
        await reading?.value
    }

    @Test func aReadThatLandsAfterTheScreenLeftIsDropped() async {
        let accounts = model()
        let viewer = SpendViewerID()
        let gate = Gate()
        let reading = accounts.show(viewer, span: .week) { _, _ in
            await gate.pass()
            return .read([line])
        }

        accounts.hide(viewer)
        await gate.open()
        await reading?.value

        #expect(accounts.state == .notRead)
    }
}
