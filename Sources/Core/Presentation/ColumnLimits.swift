import CoreGraphics

public struct ColumnLimits: Equatable, Sendable {
    public let minimum: CGFloat

    public let ideal: CGFloat

    public let maximum: CGFloat

    public init(minimum: CGFloat, ideal: CGFloat, maximum: CGFloat) {
        self.minimum = minimum
        self.ideal = min(max(ideal, minimum), maximum)
        self.maximum = maximum
    }

    public func holds(_ width: CGFloat) -> Bool {
        width >= minimum - 1 && width <= maximum + 1
    }
}
