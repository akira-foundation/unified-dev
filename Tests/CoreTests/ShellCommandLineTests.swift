import Foundation
import Testing
@testable import Core

@Suite("ShellCommandLine")
struct ShellCommandLineTests {
    @Test("operators split segments, quotes and redirections do not")
    func splitsOnOperators() {
        let line = ShellCommandLine("cd 'a b' && swift test 2>&1 | tail -5; echo \"x && y\"")
        #expect(line.segments.map(\.words) == [
            ["cd", "a b"], ["swift", "test", "2>&1"], ["tail", "-5"], ["echo", "x && y"],
        ])
        #expect(line.segments.map(\.following) == [.and, .pipe, .sequence, nil])
    }

    @Test("a trailing semicolon ends the line, a trailing ampersand backgrounds it")
    func trailingOperators() {
        #expect(ShellCommandLine("make test;").segments.last?.following == nil)
        #expect(ShellCommandLine("make test &").segments.last?.following == .background)
    }

    @Test("the script inside bash -lc is handed back whole")
    func innerScript() {
        #expect(ShellCommandLine("bash -lc 'swift test | tail'").innerScript == "swift test | tail")
        #expect(ShellCommandLine("bash script.sh").innerScript == nil)
    }

    @Test("assignments, wrappers and launchers are stepped over to the program")
    func program() {
        #expect(ShellCommandLine.program(["CI=1", "timeout", "60", "npx", "--yes", "jest"]) == ["jest"])
        #expect(ShellCommandLine.program(["swift", "test", "--filter", "X"]) == ["swift", "test", "--filter", "X"])
    }
}
