import Foundation
import Testing
@testable import Core

@Suite("An agent's output arrives whole", .tags(.subprocess), .timeLimit(.minutes(2)))
struct AgentOutputDeliveryTests {
    private static func lines(of script: String) async throws -> [String] {
        let process = StreamingProcess(executable: "/bin/sh", arguments: ["-c", script])
        var lines: [String] = []
        for try await line in process.lines { lines.append(line) }
        #expect(await process.exitStatus == 0)
        return lines
    }

    @Test("a line far longer than a pipe holds")
    func aVeryLongLine() async throws {
        let lines = try await Self.lines(of: "head -c 2000000 /dev/zero | tr '\\0' x; echo; echo after")
        #expect(lines.map(\.utf8.count) == [2_000_000, 5])
        #expect(lines.first?.utf8.allSatisfy { $0 == UInt8(ascii: "x") } == true)
        #expect(lines.last == "after")
    }

    @Test("a line written in pieces, one of them ending inside a character")
    func aLineInPieces() async throws {
        let lines = try await Self.lines(
            of: "printf 'caf\\303'; sleep 0.1; printf '\\251 o'; sleep 0.1; printf 'ne\\ntwo\\n'"
        )
        #expect(lines == ["café one", "two"])
    }

    @Test("the last line of a program that ends at once, with and without a newline", arguments: ["last\\n", "last"])
    func aProgramThatEndsAtOnce(ending: String) async throws {
        for _ in 0..<20 {
            #expect(try await Self.lines(of: "printf 'first\\n\(ending)'") == ["first", "last"])
        }
    }

    @Test("a program that writes nothing ends its output")
    func aSilentProgram() async throws {
        #expect(try await Self.lines(of: "exit 0").isEmpty)
    }

    @Test("bursts of lines, each with a terminal opened while it is read")
    func burstsBesideTerminals() async throws {
        let bursts = 20
        let size = 15_000
        let process = StreamingProcess(executable: "/bin/sh", arguments: [
            "-c", "n=0; while read go; do seq $((n + 1)) $((n + \(size))); n=$((n + \(size))); done",
        ])
        try process.start()
        defer { process.kill() }
        var lines = process.lines.makeAsyncIterator()
        var expected = 0
        for _ in 0..<bursts {
            process.writeLine("go")
            expected += 1
            #expect(try await lines.next() == String(expected))
            let terminal = try TerminalDescriptors.withheld { try InheritingChild(sleepingFor: 3_600) }
            defer { terminal.stop() }
            for _ in 1..<size {
                expected += 1
                let line = try await lines.next()
                try #require(line == String(expected))
            }
        }
        process.closeStdin()
        #expect(try await lines.next() == nil)
        #expect(await process.exitStatus == 0)
    }
}
