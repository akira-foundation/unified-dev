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
        #expect(ShellCommandLine("bash -c 'x' name").innerScript == nil)
    }

    @Test("assignments, wrappers and launchers are stepped over to the program")
    func program() {
        #expect(ShellCommandLine.program(["CI=1", "timeout", "60", "npx", "--yes", "jest"]) == ["jest"])
        #expect(ShellCommandLine.program(["env", "-u", "X", "nice", "-n", "5", "make", "test"]) == ["make", "test"])
        #expect(ShellCommandLine.program(["swift", "test", "--filter", "X"]) == ["swift", "test", "--filter", "X"])
    }

    @Test("errexit is read from set -e and set -o errexit, and turned off by +e")
    func errexit() {
        #expect(ShellCommandLine("set -euo pipefail; a; b").errexit(before: 2))
        #expect(ShellCommandLine("set -o errexit; a").errexit(before: 1))
        #expect(!ShellCommandLine("set -e; set +e; a").errexit(before: 2))
        #expect(!ShellCommandLine("a; b").errexit(before: 1))
    }

    @Test("a backslash before a newline joins the lines")
    func backslashNewline() {
        #expect(ShellCommandLine("swift \\\ntest").segments.map(\.words) == [["swift", "test"]])
    }

    @Test("heredoc bodies are skipped, tab-stripped ones and two on a line included")
    func heredocBodies() {
        #expect(ShellCommandLine("cat <<-EOF\n\tswift test\n\tEOF\necho x").segments.map(\.words) == [
            ["cat"], ["echo", "x"],
        ])
        #expect(ShellCommandLine("cat <<A <<B\nswift test\nA\nmake test\nB\necho x").segments.map(\.words) == [
            ["cat"], ["echo", "x"],
        ])
    }

    @Test("a substitution inside double quotes hides its heredoc, even one with a lone quote or bracket")
    func substitutionHeredoc() {
        let line = ShellCommandLine("gh pr create --body \"$(cat <<'EOF'\ndon't (see)\nEOF\n)\" && echo ok")
        #expect(line.segments.count == 2)
        #expect(line.segments.first?.following == .and)
        #expect(line.segments.first?.words.last?.hasPrefix("$(cat <<'EOF'") == true)
    }

    @Test("2> &1 duplicates a descriptor rather than backgrounding")
    func spacedDuplicate() {
        #expect(ShellCommandLine("swift test 2> &1").segments.map(\.following) == [nil])
    }

    @Test("arithmetic and a backtick in a heredoc body hide no operator")
    func arithmeticAndBodies() {
        #expect(ShellCommandLine("echo $((1+2)) && swift test").segments.map(\.following) == [.and, nil])
        #expect(ShellCommandLine("cat <<EOF\na ` b\nEOF\nswift test | tail").segments.map(\.following) == [
            .sequence, .pipe, nil,
        ])
    }
}
