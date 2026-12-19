import Foundation

public struct MarkdownTextMeasure: Equatable, Sendable {
    public enum Layout: Equatable, Sendable {
        case shown
        case resized(Double)
        case apart(Double)
    }

    public var layout: Layout
    public var reportedWidth: Double

    public static func plan(proposed: Double?, ideal: Double, shown: Double) -> MarkdownTextMeasure {
        let ideal = max(ideal, 1)
        guard let proposed, proposed.isFinite else {
            return MarkdownTextMeasure(layout: layout(at: ideal, ideal: ideal, shown: shown), reportedWidth: ideal)
        }
        guard proposed < 1 else {
            let layout = layout(at: proposed, ideal: ideal, shown: shown)
            return MarkdownTextMeasure(layout: layout, reportedWidth: layout == .shown ? shown : proposed)
        }
        return MarkdownTextMeasure(layout: layout(at: shown >= 1 ? shown : ideal, ideal: ideal, shown: shown), reportedWidth: 1)
    }

    public static func needsApartLayout(ideal: Double, shown: Double) -> Bool {
        shown < 1 || abs(max(ideal, 1) - shown) >= 1
    }

    private static func layout(at width: Double, ideal: Double, shown: Double) -> Layout {
        if shown >= 1, abs(width - shown) < 1 { return .shown }
        return width == ideal ? .apart(ideal) : .resized(width)
    }

    public init(layout: Layout, reportedWidth: Double) {
        self.layout = layout
        self.reportedWidth = reportedWidth
    }
}
