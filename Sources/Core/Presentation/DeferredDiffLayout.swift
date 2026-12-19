import Foundation

public struct DeferredDiffLayout: Sendable, Equatable {
    public enum Row: Sendable, Equatable {
        case code([CGFloat])
        case band
        case live
    }

    public private(set) var blocks: [String: CGFloat] = [:]
    public private(set) var height: CGFloat = 0

    public init(rows: [(id: String, row: Row)], rowHeight: CGFloat) {
        for (id, row) in rows {
            guard let block = Self.height(of: row, rowHeight: rowHeight) else { continue }
            blocks[id] = block
            height += block
        }
    }

    public static func height(of row: Row, rowHeight: CGFloat) -> CGFloat? {
        switch row {
        case let .code(heights): heights.reduce(0, +)
        case .band: rowHeight
        case .live: nil
        }
    }
}
