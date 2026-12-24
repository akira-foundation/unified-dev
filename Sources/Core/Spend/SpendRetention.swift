import Foundation

public enum SpendRetention {
    public static let days = 400

    public static let pricedOnKey = "spend.pricedOn"

    public static func oldestKept(from now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -days, to: today) ?? today
    }

    public static func mustReprice(storedPricedOn: String?, table: Date) -> Bool {
        storedPricedOn != stamp(of: table)
    }

    static let firstTableWithSeparateCacheWrites = 1_798_070_400

    static func countsCacheWritesAsInput(storedPricedOn: String?) -> Bool {
        (storedPricedOn.flatMap(Int.init) ?? 0) < firstTableWithSeparateCacheWrites
    }

    public static func stamp(of date: Date) -> String {
        String(Int(date.timeIntervalSince1970.rounded()))
    }
}
