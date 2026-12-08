public enum EqualSegmentsLayout {
    public static let labelPadding = 16.0

    public static func minimumWidth(labelWidths: [Double]) -> Double {
        guard let widest = labelWidths.max() else { return 0 }
        return (widest + labelPadding) * Double(labelWidths.count)
    }

    public static func width(proposed: Double?, labelWidths: [Double]) -> Double {
        let floor = minimumWidth(labelWidths: labelWidths)
        guard let proposed, proposed.isFinite else { return floor }
        return max(proposed, floor)
    }
}
