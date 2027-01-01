import Foundation
import Testing
@testable import Core

@Suite("Lines are put together from whatever pieces they arrive in")
struct LineBufferTests {
    @Test("the pieces do not change the lines", arguments: [1, 2, 3, 7, 100])
    func pieces(size: Int) {
        let buffer = LineBuffer()
        let bytes = Array("first\n\nsegunda ção\n\nthird\nunfinished".utf8)
        var lines: [String] = []
        for start in stride(from: 0, to: bytes.count, by: size) {
            lines += buffer.take(Data(bytes[start..<min(start + size, bytes.count)]))
        }
        #expect(lines == ["first", "segunda ção", "third"])
        #expect(buffer.unfinishedBytes == "unfinished".utf8.count)
        #expect(buffer.take(Data("\n".utf8)) == ["unfinished"])
        #expect(buffer.unfinishedBytes == 0)
    }
}
