import Foundation

public enum MarkdownStreamSource {
    public static func continues(_ text: String, settled: String) -> Bool {
        guard startsWith(text, settled) else { return false }
        guard settled.utf8.last == UInt8(ascii: "\r") else { return true }
        return text.utf8.dropFirst(settled.utf8.count).first != UInt8(ascii: "\n")
    }

    public static func prefix(of source: String, lines: Int) -> String {
        guard lines > 0 else { return "" }
        let bytes = Array(source.utf8)
        var breaks = 0
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            guard byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") else { continue }
            if byte == UInt8(ascii: "\r"), index < bytes.count, bytes[index] == UInt8(ascii: "\n") { index += 1 }
            breaks += 1
            if breaks == lines { break }
        }
        return String(decoding: bytes[..<index], as: UTF8.self)
    }

    static func startsWith(_ text: String, _ prefix: String) -> Bool {
        var text = text, prefix = prefix
        return text.withUTF8 { whole in
            prefix.withUTF8 { head in
                guard head.count <= whole.count else { return false }
                guard let start = head.baseAddress, let base = whole.baseAddress else { return head.isEmpty }
                return memcmp(base, start, head.count) == 0
            }
        }
    }
}
