import Foundation

public struct MarkdownMeasureWidths: Equatable, Sendable {
    public let capacity: Int
    public private(set) var widths: [Double] = []

    public init(capacity: Int) {
        self.capacity = max(capacity, 1)
    }

    public mutating func use(_ width: Double) -> [Double] {
        widths.removeAll { $0 == width }
        widths.insert(width, at: 0)
        guard widths.count > capacity else { return [] }
        let evicted = Array(widths[capacity...])
        widths.removeLast(widths.count - capacity)
        return evicted
    }
}
