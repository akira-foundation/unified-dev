import Foundation
import Synchronization

public final class InstalledAppList<Entry: Sendable>: Sendable {
    private struct State {
        var entries: [Entry]?
        var scannedAt = Date.distantPast
        var generation = 0
        var scanning: Int?
    }

    private let state = Mutex(State())
    private let queue = DispatchQueue(label: "io.akira.unifieddev.installed-apps", qos: .userInitiated)
    private let staleAfter: TimeInterval
    private let now: @Sendable () -> Date
    private let scan: @Sendable () -> [Entry]

    public init(
        staleAfter: TimeInterval,
        now: @escaping @Sendable () -> Date = { Date.now },
        scan: @escaping @Sendable () -> [Entry]
    ) {
        self.staleAfter = staleAfter
        self.now = now
        self.scan = scan
    }

    public var entries: [Entry] {
        refreshIfStale()
        while true {
            if let entries = state.withLock({ $0.entries }) { return entries }
            queue.sync {}
        }
    }

    public func refreshIfStale() {
        let moment = now()
        let due = state.withLock { state -> Int? in
            let isFresh = state.entries != nil && moment.timeIntervalSince(state.scannedAt) < staleAfter
            guard !isFresh, state.scanning != state.generation else { return nil }
            state.scanning = state.generation
            return state.generation
        }
        guard let due else { return }
        queue.async { self.read(generation: due) }
    }

    public func invalidate() {
        state.withLock { state in
            state.entries = nil
            state.generation += 1
        }
        refreshIfStale()
    }

    private func read(generation: Int) {
        guard state.withLock({ $0.generation }) == generation else { return }
        let found = scan()
        let moment = now()
        state.withLock { state in
            guard state.generation == generation else { return }
            state.entries = found
            state.scannedAt = moment
            state.scanning = nil
        }
    }
}
