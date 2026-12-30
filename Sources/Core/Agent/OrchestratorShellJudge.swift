import Foundation

enum OrchestratorShellJudge {
    static let gitVerbs = [
        "commit", "push", "pull", "merge", "rebase", "reset", "checkout", "switch", "restore", "stash",
        "cherry-pick", "revert", "am", "apply", "add", "rm", "mv", "clean",
    ]

    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "fish"]

    static func reads(_ command: String) -> Bool {
        let parsed = OrchestratorShellParser.parse(command)
        return parsed.isPlain && !parsed.clauses.isEmpty && parsed.clauses.allSatisfy(OrchestratorReadList.contains)
    }

    static func refuses(_ command: String) -> Bool {
        OrchestratorGitRefusal.refuses(command)
    }

    static func isAssignment(_ word: String) -> Bool {
        guard let equals = word.firstIndex(of: "="), equals != word.startIndex else { return false }
        return word[..<equals].allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }
}
