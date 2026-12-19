import Foundation

public struct TextMeasurePlan: Equatable, Sendable {
    public var layoutWidth: Double
    public var reportedWidth: Double

    public static func plan(proposed: Double?, ideal: Double, laidOut: Double) -> TextMeasurePlan {
        let ideal = max(ideal, 1)
        guard let proposed, proposed.isFinite else {
            return TextMeasurePlan(layoutWidth: ideal, reportedWidth: ideal)
        }
        guard proposed < 1 else {
            return TextMeasurePlan(layoutWidth: proposed, reportedWidth: proposed)
        }
        return TextMeasurePlan(layoutWidth: laidOut >= 1 ? laidOut : ideal, reportedWidth: 1)
    }
}
