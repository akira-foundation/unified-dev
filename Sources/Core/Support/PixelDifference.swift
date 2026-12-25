import Foundation

public struct PixelGrid: Sendable, Equatable {
    public let bytes: [UInt8]
    public let width: Int
    public let height: Int
    public let bytesPerRow: Int
    public let bytesPerPixel: Int

    public init(bytes: [UInt8], width: Int, height: Int, bytesPerRow: Int, bytesPerPixel: Int) {
        self.bytes = bytes
        self.width = width
        self.height = height
        self.bytesPerRow = bytesPerRow
        self.bytesPerPixel = bytesPerPixel
    }
}

public enum PixelDifference {
    public static let tolerance: UInt8 = 8
    public static let allowedShare = 0.001

    public static func share(_ first: PixelGrid, _ second: PixelGrid, tolerance: UInt8 = PixelDifference.tolerance) -> Double? {
        guard first.width == second.width, first.height == second.height,
              first.bytesPerPixel == second.bytesPerPixel, first.bytesPerPixel > 0, first.width > 0, first.height > 0,
              fits(first), fits(second) else { return nil }
        var differing = 0
        for row in 0..<first.height where !matches(first, second, row: row) {
            for column in 0..<first.width
            where differs(first, second, at: (row, column), tolerance: tolerance) {
                differing += 1
            }
        }
        return Double(differing) / Double(first.width * first.height)
    }

    public static func isSame(_ first: PixelGrid, _ second: PixelGrid) -> Bool {
        guard let measured = share(first, second) else { return false }
        return measured <= allowedShare
    }

    private static func fits(_ grid: PixelGrid) -> Bool {
        grid.bytesPerRow >= grid.width * grid.bytesPerPixel && grid.bytes.count >= grid.bytesPerRow * grid.height
    }

    private static func matches(_ first: PixelGrid, _ second: PixelGrid, row: Int) -> Bool {
        first.bytes.withUnsafeBytes { one in
            second.bytes.withUnsafeBytes { other in
                guard let left = one.baseAddress, let right = other.baseAddress else { return false }
                return memcmp(
                    left + row * first.bytesPerRow, right + row * second.bytesPerRow, first.width * first.bytesPerPixel
                ) == 0
            }
        }
    }

    private static func differs(
        _ first: PixelGrid, _ second: PixelGrid, at place: (row: Int, column: Int), tolerance: UInt8
    ) -> Bool {
        let one = place.row * first.bytesPerRow + place.column * first.bytesPerPixel
        let other = place.row * second.bytesPerRow + place.column * second.bytesPerPixel
        return (0..<first.bytesPerPixel).contains { channel in
            let left = first.bytes[one + channel]
            let right = second.bytes[other + channel]
            return (left > right ? left - right : right - left) > tolerance
        }
    }
}
