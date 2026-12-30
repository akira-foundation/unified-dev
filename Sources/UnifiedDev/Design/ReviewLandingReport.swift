import Foundation

#if DEBUG
@MainActor
enum ReviewLandingReport {
    static var forcedMisses = 0
    private(set) static var isSettled = false
    private static var events: [(at: Date, name: String)]?

    static var summary: String {
        guard let events, let first = events.first?.at else { return "the review was never asked to jump" }
        return events.map { String(format: "%.1fs %@", $0.at.timeIntervalSince(first), $0.name) }.joined(separator: ", ")
    }

    static func restart() {
        isSettled = false
        events = []
    }

    static func report(_ event: String, isSettled: Bool) {
        guard let recorded = events else { return }
        self.isSettled = isSettled
        guard recorded.last?.name != event else { return }
        events?.append((.now, event))
    }
}
#endif
