import Foundation
import Observation

public struct SpendViewerID: Hashable, Sendable {
    private let rawValue = UUID()

    public init() {}
}

@MainActor @Observable
public final class SpendAccountsModel {
    public typealias Reader = @Sendable (SpendSpan, Date) async -> SpendAccountsState

    public private(set) var state = SpendAccountsState.notRead
    private var stamped: Date
    @ObservationIgnored private var owner: SpendViewerID?
    @ObservationIgnored private var span: SpendSpan?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let clock: @Sendable () -> Date

    public init(clock: @escaping @Sendable () -> Date = { Date() }) {
        self.clock = clock
        stamped = clock()
    }

    public func now(for viewer: SpendViewerID) -> Date {
        let stamp = stamped
        return viewer == owner ? stamp : clock()
    }

    @discardableResult
    public func show(_ viewer: SpendViewerID, span: SpendSpan, read: @escaping Reader) -> Task<Void, Never>? {
        owner = viewer
        self.span = span
        return load(read)
    }

    @discardableResult
    public func reload(read: @escaping Reader) -> Task<Void, Never>? {
        guard owner != nil else { return nil }
        return load(read)
    }

    public func hide(_ viewer: SpendViewerID) {
        guard viewer == owner else { return }
        owner = nil
        span = nil
        generation += 1
        task?.cancel()
        task = nil
        state = .notRead
    }

    private func load(_ read: @escaping Reader) -> Task<Void, Never>? {
        guard let span else { return nil }
        let now = clock()
        if state == .notRead, stamped != now { stamped = now }
        generation += 1
        let ticket = generation
        task?.cancel()
        let reading = Task { [weak self] in
            let state = await read(span, now)
            guard let self, self.generation == ticket else { return }
            if self.stamped != now { self.stamped = now }
            if self.state != state { self.state = state }
        }
        task = reading
        return reading
    }
}
