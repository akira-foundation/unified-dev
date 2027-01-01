import Foundation

public struct ReviewDestinationReading: Equatable, Sendable {
    public enum Anchor: Equatable, Sendable {
        case fileTop
        case line
    }

    public var top: Double
    public var bottom: Double
    public var headerBottom: Double
    public var viewportHeight: Double
    public var isAtDocumentEnd: Bool

    public init(
        top: Double, bottom: Double, headerBottom: Double, viewportHeight: Double, isAtDocumentEnd: Bool
    ) {
        self.top = top
        self.bottom = bottom
        self.headerBottom = headerBottom
        self.viewportHeight = viewportHeight
        self.isAtDocumentEnd = isAtDocumentEnd
    }

    public func distance(to anchor: Anchor) -> Double {
        switch anchor {
        case .fileTop: top - headerBottom
        case .line: (top + bottom - viewportHeight) / 2
        }
    }

    public var isInView: Bool { bottom > headerBottom && top < viewportHeight }

    public func isInPlace(_ anchor: Anchor) -> Bool {
        switch anchor {
        case .fileTop:
            if abs(top - headerBottom) <= 1 { return true }
            return isAtDocumentEnd && top > headerBottom && top < viewportHeight
        case .line:
            let middle = (top + bottom) / 2
            return middle >= headerBottom && middle <= viewportHeight
        }
    }
}
