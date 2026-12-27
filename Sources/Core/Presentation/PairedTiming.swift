public struct PairedTiming: Sendable, Equatable {
    private var early: [Double] = []
    private var late: [Double] = []

    public init() {}

    public var pairs: Int { early.count }

    public mutating func add(early: Double, late: Double) {
        self.early.append(early)
        self.late.append(late)
    }

    public var growth: Double {
        let start = Self.median(early)
        return start > 0 ? Self.median(late) / start : 0
    }

    public func holds(limit: Double, allowance: Double) -> Bool {
        guard pairs > 0 else { return false }
        return Self.median(late) <= Self.median(early) * limit + allowance
    }

    private static func median(_ values: [Double]) -> Double {
        ProbeStats.percentile(0.5, of: values.sorted())
    }
}
