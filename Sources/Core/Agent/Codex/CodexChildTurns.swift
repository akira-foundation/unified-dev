import Foundation
import Synchronization

final class CodexChildTurns: Sendable {
    private let state = Mutex<[String: String]>([:])
    func replace(_ turns: [String: String]) { state.withLock { $0 = turns } }
    var snapshot: [String: String] { state.withLock { $0 } }
}

public enum CodexFamilyStop {
    public static func interrupt(
        _ turns: [String: String],
        budget: Duration = .seconds(10),
        concurrency: Int = 8,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now },
        send: @escaping @Sendable (String, String, Duration) async -> Void
    ) async {
        let deadline = now().advanced(by: budget)
        await withTaskGroup(of: Void.self) { group in
            var pending = turns.makeIterator()
            func add(_ child: (key: String, value: String)) {
                group.addTask {
                    let remaining = now().duration(to: deadline)
                    guard remaining > .zero, !Task.isCancelled else { return }
                    await send(child.key, child.value, min(.seconds(3), remaining))
                }
            }
            for _ in 0..<max(1, concurrency) {
                if let child = pending.next() { add(child) }
            }
            while await group.next() != nil {
                guard now() < deadline, !Task.isCancelled else {
                    group.cancelAll()
                    return
                }
                if let child = pending.next() { add(child) }
            }
        }
    }
}
