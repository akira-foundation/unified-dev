import Foundation

public struct UnixSocketLimits: Sendable, Hashable {
    public var firstLine: Duration?
    public var write: Duration?
    public var lineBytes: Int
    public var queuedLines: Int
    public var queuedBytes: Int

    public init(
        firstLine: Duration? = nil,
        write: Duration? = nil,
        lineBytes: Int = .max,
        queuedLines: Int = .max,
        queuedBytes: Int = .max
    ) {
        self.firstLine = firstLine
        self.write = write
        self.lineBytes = lineBytes
        self.queuedLines = queuedLines
        self.queuedBytes = queuedBytes
    }

    public static let none = UnixSocketLimits()

    public static let served = UnixSocketLimits(
        firstLine: .seconds(30),
        write: .seconds(60),
        lineBytes: 16 * 1_024 * 1_024,
        queuedLines: 4_096,
        queuedBytes: 64 * 1_024 * 1_024
    )
}

enum UnixSocketBreach: String, Sendable {
    case silent = "it did not identify itself in time"
    case notReading = "it did not read what it was sent in time"
    case lineTooLong = "a line was longer than the bridge takes"
    case queueTooLong = "too many requests were waiting to be read"
}
