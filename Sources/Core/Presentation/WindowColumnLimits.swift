import CoreGraphics

public struct WindowColumnLimits: Equatable, Sendable {
    public let sidebar: ColumnLimits

    public let centre: ColumnLimits

    public let inspector: ColumnLimits

    public init(sidebar: ColumnLimits, centre: ColumnLimits, inspector: ColumnLimits) {
        self.sidebar = sidebar
        self.centre = centre
        self.inspector = inspector
    }

    public func complaint(about split: ColumnSplit) -> String? {
        if let width = split.sidebar, !sidebar.holds(width) {
            return "the sidebar is \(width) wide, outside \(sidebar.minimum) to \(sidebar.maximum)"
        }
        if !centre.holds(split.centre) {
            return "the centre is \(split.centre) wide, under its minimum of \(centre.minimum)"
        }
        if let width = split.inspector, !inspector.holds(width) {
            return "the inspector is \(width) wide, outside \(inspector.minimum) to \(inspector.maximum)"
        }
        guard abs(split.total - split.window) <= 1 else {
            return "the columns add up to \(split.total) in a window of \(split.window)"
        }
        return nil
    }
}

extension WindowWidths {
    public func limits(
        sidebarCeiling: CGFloat,
        idealSidebar: CGFloat,
        idealCentre: CGFloat,
        idealInspector: CGFloat,
        inspectorCeiling: CGFloat
    ) -> WindowColumnLimits {
        WindowColumnLimits(
            sidebar: ColumnLimits(
                minimum: sidebarMinimum, ideal: idealSidebar, maximum: max(sidebarCeiling, sidebarMinimum)
            ),
            centre: ColumnLimits(minimum: detail, ideal: idealCentre, maximum: .infinity),
            inspector: ColumnLimits(minimum: inspector, ideal: idealInspector, maximum: inspectorCeiling)
        )
    }
}
