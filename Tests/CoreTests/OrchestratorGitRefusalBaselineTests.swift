import Testing
@testable import Core

@Suite("What v1.3.3 refused is still refused")
struct OrchestratorGitRefusalBaselineTests {
    private static let shellWords = [
        "-c", "-ec", "-x", "-o", "+x", "--", "--login", "--command", "--command=ls", "ls", "'git push'", "'-x; git push'",
    ]
    private static let prefixWords = ["env", "sudo", "command", "exec", "nohup", "time", "A=1"]
    private static let commands = [
        "git push", "/usr/bin/git push", "git -C x push", "git -c a.b=c push", "git --no-pager push", "sh -c 'git push'",
    ]

    private static func sequences(of words: [String], upTo length: Int) -> [String] {
        var longest = [""]
        var all = longest
        for _ in 0..<length {
            longest = longest.flatMap { start in words.map { "\(start)\($0) " } }
            all += longest
        }
        return all
    }

    private static func lost(_ commands: [String]) -> [String] {
        commands.filter { OrchestratorGitRefusalBaseline.refuses($0) && !OrchestratorShellJudge.refuses($0) }
    }

    @Test("whatever a shell is handed", arguments: ["sh", "bash", "zsh", "dash", "fish"])
    func shellsLoseNothing(_ shell: String) {
        let written = Self.sequences(of: Self.shellWords, upTo: 3).map { "\(shell) \($0)" }
        #expect(written.contains(where: OrchestratorGitRefusalBaseline.refuses))
        #expect(Self.lost(written).isEmpty)
    }

    @Test("whatever comes before the command", arguments: commands)
    func prefixesLoseNothing(_ command: String) {
        let written = Self.sequences(of: Self.prefixWords, upTo: 3).map { $0 + command }
        #expect(written.allSatisfy(OrchestratorGitRefusalBaseline.refuses))
        #expect(Self.lost(written).isEmpty)
    }
}
