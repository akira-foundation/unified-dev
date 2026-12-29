import CoreGraphics

public struct ColumnSplit: Equatable, Sendable {
    public let window: CGFloat

    public let sidebar: CGFloat?

    public let centre: CGFloat

    public let inspector: CGFloat?

    public let divider: CGFloat

    public init(window: CGFloat, sidebar: CGFloat?, centre: CGFloat, inspector: CGFloat?, divider: CGFloat) {
        self.window = window
        self.sidebar = sidebar
        self.centre = centre
        self.inspector = inspector
        self.divider = divider
    }

    public var total: CGFloat {
        [sidebar, inspector].compactMap { $0 }.reduce(centre) { $0 + $1 + divider }
    }
}
