import Foundation
import Synchronization

final class LineBuffer: Sendable {
    private let pending = Mutex(Data())

    var unfinishedBytes: Int { pending.withLock { $0.count } }

    func take(_ data: Data) -> [String] {
        pending.withLock { pending in
            var lines: [String] = []
            var rest = data[...]
            while let end = rest.firstIndex(of: UInt8(ascii: "\n")) {
                pending.append(rest[rest.startIndex..<end])
                if !pending.isEmpty { lines.append(String(decoding: pending, as: UTF8.self)) }
                pending = Data()
                rest = rest[rest.index(after: end)...]
            }
            pending.append(rest)
            return lines
        }
    }
}
