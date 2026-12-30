import Foundation
import Synchronization
import Testing
@testable import Core

@Suite("The installed applications a menu offers", .timeLimit(.minutes(5)))
struct InstalledAppListTests {
    private final class Machine: Sendable {
        private struct State {
            var apps = ["Zed"]
            var scans = 0
            var mainThreadScans = 0
            var moment = Date(timeIntervalSince1970: 0)
            var isHeld = false
        }

        private static let stuck: TimeInterval = 240

        private let state = Mutex(State())
        private let permits = DispatchSemaphore(value: 0)

        var scans: Int { state.withLock { $0.scans } }
        var mainThreadScans: Int { state.withLock { $0.mainThreadScans } }

        func install(_ app: String) { state.withLock { $0.apps.append(app) } }
        func pass(_ seconds: TimeInterval) { state.withLock { $0.moment.addTimeInterval(seconds) } }
        func holdScans() { state.withLock { $0.isHeld = true } }
        func finishOneScan() { permits.signal() }
        func letScansGo() {
            state.withLock { $0.isHeld = false }
            permits.signal()
        }

        func list() -> InstalledAppList<String> {
            InstalledAppList(staleAfter: 60, now: { self.state.withLock { $0.moment } }, scan: { self.scan() })
        }

        private func scan() -> [String] {
            let (found, isHeld) = state.withLock { state in
                state.scans += 1
                if Thread.isMainThread { state.mainThreadScans += 1 }
                return (state.apps, state.isHeld)
            }
            if isHeld, permits.wait(timeout: .now() + Self.stuck) == .timedOut {
                Issue.record("the test never let this scan go, so a reader is waiting for it")
            }
            return found
        }
    }

    private func settled(_ condition: () -> Bool) async throws {
        while !condition() { try await Task.sleep(for: .milliseconds(2)) }
    }

    @Test("the first menu is complete and its scan is not on the main thread")
    @MainActor
    func theFirstMenuIsComplete() {
        let machine = Machine()

        #expect(machine.list().entries == ["Zed"])
        #expect(machine.scans == 1)
        #expect(machine.mainThreadScans == 0)
    }

    @Test("a menu opened while the launch scan is running gets that scan whole, not a second one")
    func aMenuJoinsTheRunningScan() async throws {
        let machine = Machine()
        machine.holdScans()
        defer { machine.letScansGo() }
        let list = machine.list()
        list.refreshIfStale()
        try await settled { machine.scans == 1 }
        list.refreshIfStale()

        async let menu = Task.detached { list.entries }.value
        machine.finishOneScan()

        #expect(await menu == ["Zed"])
        #expect(machine.scans == 1)
    }

    @Test("a fresh list is not read again")
    func aFreshListIsKept() {
        let machine = Machine()
        let list = machine.list()
        _ = list.entries
        machine.pass(59)
        list.refreshIfStale()

        #expect(list.entries == ["Zed"])
        #expect(machine.scans == 1)
    }

    @Test("a stale list answers at once and is replaced behind the menu")
    func aStaleListAnswersAtOnce() async throws {
        let machine = Machine()
        let list = machine.list()
        _ = list.entries
        machine.install("Nova")
        machine.pass(60)
        machine.holdScans()
        defer { machine.letScansGo() }

        #expect(list.entries == ["Zed"])
        try await settled { machine.scans == 2 }
        #expect(list.entries == ["Zed"])
        machine.finishOneScan()
        try await settled { list.entries == ["Zed", "Nova"] }
        #expect(machine.scans == 2)
    }

    @Test("a change the owner makes reaches the next menu, however fresh the list was")
    func aChangeReachesTheNextMenu() {
        let machine = Machine()
        let list = machine.list()
        _ = list.entries
        machine.install("Nova")
        list.invalidate()

        #expect(list.entries == ["Zed", "Nova"])
    }

    @Test("a scan that began before the owner changed the list never answers for it")
    func anOvertakenScanIsDiscarded() async throws {
        let machine = Machine()
        machine.holdScans()
        defer { machine.letScansGo() }
        let list = machine.list()
        list.refreshIfStale()
        try await settled { machine.scans == 1 }
        machine.install("Nova")
        list.invalidate()
        machine.finishOneScan()
        try await settled { machine.scans == 2 }

        async let menu = Task.detached { list.entries }.value
        try await Task.sleep(for: .milliseconds(50))
        machine.finishOneScan()

        #expect(await menu == ["Zed", "Nova"])
    }

    @Test("several changes in a row cost one scan more, not one each")
    func overtakenScansNeverStart() async throws {
        let machine = Machine()
        machine.holdScans()
        defer { machine.letScansGo() }
        let list = machine.list()
        list.refreshIfStale()
        try await settled { machine.scans == 1 }
        for _ in 0..<3 { list.invalidate() }
        for _ in 0..<4 { machine.finishOneScan() }

        #expect(list.entries == ["Zed"])
        #expect(machine.scans == 2)
    }
}
