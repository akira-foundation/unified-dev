import Foundation

public struct MarkdownTextMeasure: Equatable, Sendable {
    public var layoutWidth: Double
    public var reportedWidth: Double
    public var usesShownLayout: Bool

    public static func plan(proposed: Double?, ideal: Double, shown: Double) -> MarkdownTextMeasure {
        let ideal = max(ideal, 1)
        guard let proposed, proposed.isFinite else {
            return MarkdownTextMeasure(at: ideal, reporting: ideal, shown: shown)
        }
        guard proposed < 1 else {
            return MarkdownTextMeasure(at: proposed, reporting: proposed, shown: shown)
        }
        return MarkdownTextMeasure(at: shown >= 1 ? shown : ideal, reporting: 1, shown: shown)
    }

    private init(at width: Double, reporting reported: Double, shown: Double) {
        layoutWidth = width
        reportedWidth = reported
        usesShownLayout = shown >= 1 && width == shown
    }

    public init(layoutWidth: Double, reportedWidth: Double, usesShownLayout: Bool) {
        self.layoutWidth = layoutWidth
        self.reportedWidth = reportedWidth
        self.usesShownLayout = usesShownLayout
    }
}
