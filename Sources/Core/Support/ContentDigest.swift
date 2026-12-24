import CryptoKit
import Foundation

enum ContentDigest {
    static func of(_ parts: [Data]) -> String {
        var hash = SHA256()
        for part in parts {
            hash.update(data: Data("\(part.count):".utf8))
            hash.update(data: part)
        }
        return written(hash.finalize())
    }

    static func plain(_ contents: Data) -> String { written(SHA256.hash(data: contents)) }

    private static func written(_ digest: SHA256.Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    static func of(_ labels: String..., contents: Data) -> String {
        of(labels.map { Data($0.utf8) } + [contents])
    }
}
