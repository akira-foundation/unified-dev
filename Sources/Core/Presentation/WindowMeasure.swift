import CoreGraphics

public struct WindowMeasure: Equatable, Sendable {
    public let width: CGFloat

    public let floor: CGFloat

    public init(width: CGFloat, floor: CGFloat) {
        self.width = width
        self.floor = floor
    }

    public func width(askedFor floor: CGFloat) -> CGFloat {
        floor > self.floor ? max(width, floor) : width
    }
}
